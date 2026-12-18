#!/usr/bin/env bash
# bootstrap.sh: turn a fresh Debian 13 host into the site's server.
#
# This is the source template. Build the runnable, self-contained script
# with `make bootstrap`, which inlines the files named by the include lines
# below and writes dist/bootstrap.sh.
#
# Run as root. It is safe to re-run, which is also how updated configs or
# scripts reach an existing server. Optional inputs:
#
#   SITE_REPO   GitHub repo that publishes releases
#               (default BrandonDHaskell/BrandonDHaskell-React-Site)
#   SWAP_SIZE   Swap file size (default 512M)
#   SSM_AGENT   1 to install the Session Manager agent, 0 to skip
#               (default: install when running on EC2)
#
# The Cloudflare Origin Certificate is not handled here: place it at
# /etc/ssl/site/origin.pem and origin.key (see docs/deployment.md) and
# re-run, and the nginx site is enabled.
set -euo pipefail

readonly SSL_DIR=/etc/ssl/site

log() { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
die() {
	printf 'bootstrap: error: %s\n' "$*" >&2
	exit 1
}

# install_file <path> <mode> <owner:group>, contents on stdin. Writes only
# when the contents changed; returns 0 if it wrote, 1 if unchanged.
install_file() {
	local dest=$1 mode=$2 owner=$3 tmp
	tmp=$(mktemp)
	cat >"$tmp"
	if [[ -f $dest ]] && cmp -s "$tmp" "$dest"; then
		rm -f "$tmp"
		return 1
	fi
	install -D -m "$mode" -o "${owner%%:*}" -g "${owner##*:}" "$tmp" "$dest"
	rm -f "$tmp"
	note "wrote $dest"
}

preflight() {
	[[ $EUID -eq 0 ]] || die "run as root (sudo bash bootstrap.sh)"
	# shellcheck source=/dev/null
	. /etc/os-release
	[[ ${ID:-} == debian ]] || die "expected Debian, found ${ID:-unknown}"
	[[ ${VERSION_ID:-} == 13 ]] ||
		printf 'bootstrap: warning: written for Debian 13, found %s\n' "${VERSION_ID:-?}" >&2
}

install_packages() {
	log "Installing packages"
	export DEBIAN_FRONTEND=noninteractive
	apt-get update -q
	apt-get install -yq --no-install-recommends \
		ca-certificates curl nginx sqlite3 unattended-upgrades
}

on_ec2() {
	curl -fsS --max-time 2 -X PUT http://169.254.169.254/latest/api/token \
		-H 'X-aws-ec2-metadata-token-ttl-seconds: 60' -o /dev/null 2>/dev/null
}

install_ssm_agent() {
	local want=${SSM_AGENT:-}
	if [[ -z $want ]]; then
		if on_ec2; then want=1; else want=0; fi
	fi
	[[ $want == 1 ]] || return 0

	log "Installing the Session Manager agent"
	if dpkg -s amazon-ssm-agent >/dev/null 2>&1; then
		note "already installed"
	else
		local arch tmp
		arch=$(dpkg --print-architecture)
		[[ $arch == amd64 || $arch == arm64 ]] || die "no SSM agent build for $arch"
		tmp=$(mktemp -d)
		# Debian has no packaged agent; this is AWS's official build
		curl -fsSL --proto '=https' -o "$tmp/amazon-ssm-agent.deb" \
			"https://s3.amazonaws.com/ec2-downloads-windows/SSMAgent/latest/debian_$arch/amazon-ssm-agent.deb"
		dpkg -i "$tmp/amazon-ssm-agent.deb"
		rm -rf "$tmp"
	fi
	systemctl enable --now --quiet amazon-ssm-agent
}

configure_updates() {
	log "Enabling automatic security updates"
	install_file /etc/apt/apt.conf.d/20auto-upgrades 0644 root:root <<'EOF' || true
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
	# Debian's defaults already cover security updates; reboot for kernel
	# updates at a quiet hour (UTC on Debian's cloud images)
	install_file /etc/apt/apt.conf.d/52site-unattended-upgrades 0644 root:root <<'EOF' || true
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "09:30";
EOF
}

configure_system() {
	log "Tuning the host"
	local size=${SWAP_SIZE:-512M}
	# A little swap keeps apt and spikes away from the OOM killer on a
	# 1 GB instance; low swappiness keeps it a last resort
	if [[ ! -f /swapfile ]]; then
		fallocate -l "$size" /swapfile
		chmod 600 /swapfile
		mkswap /swapfile >/dev/null
		note "created $size swap file"
	fi
	grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >>/etc/fstab
	swapon --show=NAME --noheadings | grep -qx /swapfile || swapon /swapfile
	if install_file /etc/sysctl.d/90-site.conf 0644 root:root <<'EOF'; then
vm.swappiness = 10
EOF
		sysctl -q --system
	fi

	if install_file /etc/systemd/journald.conf.d/90-site.conf 0644 root:root <<'EOF'; then
[Journal]
SystemMaxUse=100M
MaxRetentionSec=1month
EOF
		systemctl restart systemd-journald
	fi

	# Access is through Session Manager and port 22 stays closed, but if it
	# is ever opened in an emergency: keys only, no root logins
	if command -v sshd >/dev/null &&
		install_file /etc/ssh/sshd_config.d/90-site.conf 0644 root:root <<'EOF'; then
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
EOF
		sshd -t
		systemctl reload ssh
	fi
}

create_layout() {
	log "Creating the site user and directories"
	id site >/dev/null 2>&1 ||
		useradd --system --home-dir /var/lib/site --no-create-home --shell /usr/sbin/nologin site

	install -d -m 0755 -o root -g root /opt/site /opt/site/releases
	install -d -m 0700 -o root -g root /opt/site/incoming /var/lib/site-backups
	install -d -m 0750 -o root -g site /etc/site

	if [[ ! -f /etc/site/site.env ]]; then
		install_file /etc/site/site.env 0640 root:site <<'EOF' || true
#@include deploy/site.env.example
EOF
	fi
	install_file /etc/site/deploy.conf 0644 root:root <<<"SITE_REPO=${SITE_REPO:-BrandonDHaskell/BrandonDHaskell-React-Site}" || true
}

install_site() {
	log "Installing the site service and release scripts"
	install_file /usr/local/sbin/site-activate 0755 root:root <<'SITE_ACTIVATE_EOF' || true
#@include deploy/site-activate
SITE_ACTIVATE_EOF
	install_file /usr/local/sbin/site-deploy 0755 root:root <<'SITE_DEPLOY_EOF' || true
#@include deploy/site-deploy
SITE_DEPLOY_EOF
	install_file /etc/systemd/system/site.service 0644 root:root <<'EOF' || true
#@include deploy/site.service
EOF
	systemctl daemon-reload
	systemctl enable --quiet site
	# A fresh server has no release until the first site-deploy
	if [[ -e /opt/site/current ]]; then
		systemctl restart site
	fi
}

configure_nginx() {
	log "Configuring nginx"
	install_file /usr/local/sbin/cloudflare-ips 0755 root:root <<'CLOUDFLARE_IPS_EOF' || true
#@include deploy/cloudflare-ips
CLOUDFLARE_IPS_EOF
	install_file /etc/systemd/system/cloudflare-ips.service 0644 root:root <<'EOF' || true
#@include deploy/cloudflare-ips.service
EOF
	install_file /etc/systemd/system/cloudflare-ips.timer 0644 root:root <<'EOF' || true
#@include deploy/cloudflare-ips.timer
EOF
	systemctl daemon-reload
	systemctl enable --now --quiet cloudflare-ips.timer
	# The site config includes this list, so it must exist first
	/usr/local/sbin/cloudflare-ips || [[ -s /etc/nginx/cloudflare-ips.conf ]] ||
		die "could not fetch Cloudflare's IP ranges"

	install -d -m 0750 -o root -g root "$SSL_DIR"
	install_file "$SSL_DIR/cloudflare-origin-pull-ca.pem" 0644 root:root <<'EOF' || true
#@include deploy/nginx/cloudflare-origin-pull-ca.pem
EOF
	install_file /etc/nginx/sites-available/site.conf 0644 root:root <<'EOF' || true
#@include deploy/nginx/site.conf
EOF
	# The packaged welcome page is not wanted on a production host
	rm -f /etc/nginx/sites-enabled/default

	if [[ -s $SSL_DIR/origin.pem && -s $SSL_DIR/origin.key ]]; then
		chmod 0600 "$SSL_DIR/origin.key"
		ln -sfn ../sites-available/site.conf /etc/nginx/sites-enabled/site.conf
	else
		rm -f /etc/nginx/sites-enabled/site.conf
		note "no origin certificate in $SSL_DIR yet; the site stays disabled"
		note "add origin.pem and origin.key, then re-run this script"
	fi

	nginx -t -q || die "nginx rejected its configuration"
	systemctl enable --quiet nginx
	systemctl reload-or-restart nginx
}

main() {
	preflight
	install_packages
	install_ssm_agent
	configure_updates
	configure_system
	create_layout
	install_site
	configure_nginx
	log "Done. Next: docs/deployment.md, 'After bootstrap'."
}

main "$@"
