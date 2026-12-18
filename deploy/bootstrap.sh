#!/usr/bin/env bash
# bootstrap.sh: turn a fresh Debian 12 or 13 host into the site's server.
#
# This is the source template. Build the runnable, self-contained script
# with `make bootstrap`, which inlines the files named by the include lines
# below and writes dist/bootstrap.sh.
#
# Run as root. It is safe to re-run, which is also how updated units or
# site-activate reach an existing server. Inputs, all optional:
#
#   DEPLOY_PUBKEY  Public key for the deploy user (first run needs it)
#   TUNNEL_TOKEN   Cloudflare Tunnel token. Prompted for when omitted on a
#                  terminal; never put it in Lightsail's launch script,
#                  which is stored as instance user data
#   SWAP_SIZE      Swap file size (default 512M)
set -euo pipefail

log() { printf '\n==> %s\n' "$*"; }
die() {
	printf 'bootstrap: error: %s\n' "$*" >&2
	exit 1
}

# install_file <path> <mode> <owner:group>, contents on stdin. Writes only
# when the contents changed, and reports whether they did.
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
	printf '    wrote %s\n' "$dest"
}

preflight() {
	[[ $EUID -eq 0 ]] || die "run as root (sudo bash bootstrap.sh)"
	# shellcheck source=/dev/null
	. /etc/os-release
	[[ ${ID:-} == debian ]] || die "expected Debian, found ${ID:-unknown}"
	case ${VERSION_ID:-} in
	12 | 13) ;;
	*) printf 'bootstrap: warning: untested Debian %s\n' "${VERSION_ID:-?}" >&2 ;;
	esac
}

install_packages() {
	log "Installing packages"
	export DEBIAN_FRONTEND=noninteractive
	apt-get update -q
	apt-get install -yq --no-install-recommends \
		ca-certificates curl gnupg sqlite3 unattended-upgrades

	# cloudflared comes from Cloudflare's own repository, pinned by key
	install -d -m 0755 /usr/share/keyrings
	if [[ ! -s /usr/share/keyrings/cloudflare-main.gpg ]]; then
		curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o /usr/share/keyrings/cloudflare-main.gpg
	fi
	install_file /etc/apt/sources.list.d/cloudflared.list 0644 root:root <<'EOF' || true
deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main
EOF
	apt-get update -q
	apt-get install -yq --no-install-recommends cloudflared
}

configure_updates() {
	log "Enabling automatic security updates"
	install_file /etc/apt/apt.conf.d/20auto-upgrades 0644 root:root <<'EOF' || true
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
	# Debian security updates are on by default; add cloudflared, which
	# Cloudflare stops supporting about a year after each release, and
	# reboot for kernel updates in a quiet hour.
	install_file /etc/apt/apt.conf.d/52site-unattended-upgrades 0644 root:root <<'EOF' || true
Unattended-Upgrade::Origins-Pattern {
	"site=pkg.cloudflare.com";
};
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "09:30";
EOF
}

configure_system() {
	log "Tuning for a small instance"
	local size=${SWAP_SIZE:-512M}
	# A little swap keeps apt and the occasional spike from invoking the
	# OOM killer on 512 MB; low swappiness keeps it a last resort.
	if [[ ! -f /swapfile ]]; then
		fallocate -l "$size" /swapfile
		chmod 600 /swapfile
		mkswap /swapfile >/dev/null
		printf '    created %s swap file\n' "$size"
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

	# The tunnel is the only way in; keys only, no root logins
	if install_file /etc/ssh/sshd_config.d/90-site.conf 0644 root:root <<'EOF'; then
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
EOF
		sshd -t
		systemctl reload ssh
	fi
}

create_users() {
	log "Creating users and directories"
	id site >/dev/null 2>&1 ||
		useradd --system --home-dir /var/lib/site --no-create-home --shell /usr/sbin/nologin site
	id deploy >/dev/null 2>&1 ||
		useradd --system --create-home --home-dir /home/deploy --shell /bin/bash deploy

	install -d -m 0700 -o deploy -g deploy /home/deploy/.ssh
	if [[ -n ${DEPLOY_PUBKEY:-} ]]; then
		# restrict: no forwarding or pty, so the key can only upload and run
		# commands, and its one sudo rule is site-activate
		install_file /home/deploy/.ssh/authorized_keys 0600 deploy:deploy <<<"restrict $DEPLOY_PUBKEY" || true
	elif [[ ! -s /home/deploy/.ssh/authorized_keys ]]; then
		printf 'bootstrap: warning: no DEPLOY_PUBKEY given; deploys will fail until one is set\n' >&2
	fi

	install -d -m 0755 -o root -g root /opt/site /opt/site/releases
	install -d -m 0750 -o deploy -g deploy /opt/site/incoming
	install -d -m 0750 -o root -g site /etc/site
	install -d -m 0700 -o root -g root /var/lib/site-backups

	if [[ ! -f /etc/site/site.env ]]; then
		install_file /etc/site/site.env 0640 root:site <<'EOF'
#@include deploy/site.env.example
EOF
	fi
}

install_site() {
	log "Installing the site service and activation script"
	install_file /usr/local/sbin/site-activate 0755 root:root <<'SITE_ACTIVATE_EOF' || true
#@include deploy/site-activate
SITE_ACTIVATE_EOF

	local sudoers
	sudoers=$(mktemp)
	cat >"$sudoers" <<'EOF'
# The deploy user may switch releases and nothing else
deploy ALL=(root) NOPASSWD: /usr/local/sbin/site-activate
EOF
	visudo -cqf "$sudoers" || die "generated sudoers rule is invalid"
	install_file /etc/sudoers.d/site-deploy 0440 root:root <"$sudoers" || true
	rm -f "$sudoers"

	install_file /etc/systemd/system/site.service 0644 root:root <<'EOF' || true
#@include deploy/site.service
EOF
	install_file /etc/systemd/system/cloudflared.service 0644 root:root <<'EOF' || true
#@include deploy/cloudflared.service
EOF
	systemctl daemon-reload
	systemctl enable --quiet site
	# A fresh server has no release until the first deploy
	if [[ -e /opt/site/current ]]; then
		systemctl restart site
	fi
}

configure_tunnel() {
	log "Configuring Cloudflare Tunnel"
	local token=${TUNNEL_TOKEN:-}
	if [[ -z $token && ! -s /etc/cloudflared/tunnel.env && -t 0 ]]; then
		read -rsp 'Paste the tunnel token (input hidden, Enter to skip): ' token
		echo
	fi
	if [[ -n $token ]]; then
		install_file /etc/cloudflared/tunnel.env 0600 root:root <<<"TUNNEL_TOKEN=$token" || true
	fi

	if [[ -s /etc/cloudflared/tunnel.env ]]; then
		systemctl enable --quiet cloudflared
		systemctl restart cloudflared
		printf '    cloudflared is running\n'
	else
		printf '    no token yet; re-run this script on a terminal to add one\n'
	fi
}

main() {
	preflight
	install_packages
	configure_updates
	configure_system
	create_users
	install_site
	configure_tunnel
	log "Done. Next: docs/deployment.md, 'After bootstrap'."
}

main "$@"
