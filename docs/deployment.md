# Deployment

Production is one Go binary (the client build is embedded in it) behind
nginx on an EC2 t2.micro running Debian 13, with Cloudflare in front. All
server configuration lives in [`deploy/`](../deploy) and is applied by one
idempotent script, so the server can be rebuilt from scratch at any time.

```text
visitor ──HTTPS──▶ Cloudflare ──HTTPS + client cert──▶ nginx :443 ──▶ Go server 127.0.0.1:4000
                   (public TLS)  (Full strict, AOP)    (EC2, Elastic IP)

GitHub Actions ──▶ GitHub Release ◀──pull── `sudo site-deploy` (run from Session Manager)
```

- **Traffic:** Cloudflare connects with Full (strict) TLS and Authenticated
  Origin Pulls (AOP). nginx presents a Cloudflare Origin Certificate and
  accepts only connections that present Cloudflare's client certificate, so
  requests sent straight to the Elastic IP are refused. nginx takes the
  visitor address from `CF-Connecting-IP` only for Cloudflare's IP ranges
  and passes it to Go for rate limiting.
- **Releases:** every push to `main` that passes CI is published as a GitHub
  Release `release-<sha7>` holding the server binary for amd64 and arm64,
  SHA-256 checksums, and a signed build provenance attestation.
- **Deploys:** you run `sudo site-deploy` on the server from a Session
  Manager shell. It downloads a release, verifies its checksum, and calls
  `site-activate`, which backs up SQLite databases, switches the
  `/opt/site/current` symlink atomically, restarts the service, and rolls
  back by itself if `/healthz` fails. GitHub never connects to the server
  and holds no server credentials.
- **Access:** AWS Systems Manager Session Manager in the AWS console. Port 22
  stays closed; sessions need only the instance's IAM role.

## Layout on the server

| Path | Owner | Purpose |
|---|---|---|
| `/opt/site/releases/<sha>/server` | root | Installed releases (newest 5 kept) |
| `/opt/site/current` | root | Symlink to the live release |
| `/etc/site/site.env` | root:site 0640 | Server configuration and future secrets |
| `/etc/site/deploy.conf` | root | `SITE_REPO`, the repo that publishes releases |
| `/var/lib/site/` | site | Working directory and SQLite databases |
| `/var/lib/site-backups/` | root 0700 | Pre-deploy SQLite backups (newest 5 per database) |
| `/etc/ssl/site/` | root 0750 | Origin certificate and key, Cloudflare's AOP CA |
| `/etc/nginx/sites-available/site.conf` | root | The only enabled nginx site |
| `/etc/nginx/cloudflare-ips.conf` | root | Cloudflare ranges for `real_ip`, refreshed weekly |
| `/usr/local/sbin/site-deploy`, `site-activate`, `cloudflare-ips` | root | Release and maintenance scripts |

`make bootstrap` inlines everything in `deploy/` into one script,
`dist/bootstrap.sh`, which every release also publishes.

## Building a fresh server

### 1. AWS

1. **IAM role.** IAM → Roles → Create role → AWS service, EC2 → attach the
   `AmazonSSMManagedInstanceCore` policy. Name it, for example, `site-ec2`.
2. **Security group** `site-web`:
   - Inbound: HTTPS (443) from Cloudflare's IPv4 ranges
     ([list](https://www.cloudflare.com/ips-v4)), one rule per range. AOP
     already refuses non-Cloudflare clients; this keeps them from reaching
     nginx at all.
   - No rules for 22 or 80.
   - Outbound: leave the default (all), needed for apt, GitHub Releases and
     Session Manager.
3. **Launch the instance:** t2.micro, AMI **Debian 13 (trixie) amd64**
   published by Debian (owner account `136693071363`), 8 GB gp3, the
   `site-web` security group, the `site-ec2` IAM role (Advanced details →
   IAM instance profile), no key pair. Under Advanced details → User data,
   paste [`deploy/user-data.sh`](../deploy/user-data.sh). Debian's image has
   no Session Manager agent, and this installs it at first boot.
4. **First shell.** After a minute or two the instance shows as Online in
   Systems Manager → Fleet Manager. Connect → Session Manager opens a shell.
   Port 22 is never opened.

### 2. Cloudflare origin certificate

1. SSL/TLS → Origin Server → Create Certificate (RSA or ECDSA, hostnames
   `brandondhaskell.com` and `*.brandondhaskell.com`, 15 years).
2. On the server, create both files by pasting each one, then Ctrl-D:

   ```bash
   sudo install -d -m 0750 /etc/ssl/site
   sudo install -m 0644 /dev/stdin /etc/ssl/site/origin.pem
   sudo install -m 0600 /dev/stdin /etc/ssl/site/origin.key
   ```

   The key never goes into the repo or a chat. If you keep the current
   server's certificate instead, copy the same two files across.

### 3. Bootstrap

Each release also carries `bootstrap.sh` (built by `make bootstrap`). In the
Session Manager shell:

```bash
cd /tmp
base=https://github.com/BrandonDHaskell/BrandonDHaskell-React-Site/releases/latest/download
curl -fsSLO "$base/bootstrap.sh" && curl -fsSLO "$base/bootstrap.sh.sha256"
sha256sum -c bootstrap.sh.sha256 && sudo bash bootstrap.sh
```

It installs nginx and sqlite3 (and the Session Manager agent, if user data did not), turns on
unattended upgrades, adds swap, caps the journal, creates the `site` user and
directories, installs the systemd units and scripts, and enables the nginx
site once the certificate is in place. Re-running it is safe.

### 4. After bootstrap

1. Review `/etc/site/site.env` and move over any settings from the old
   server's dotenv file. It is created once from
   [`deploy/site.env.example`](../deploy/site.env.example) and never
   overwritten.
2. Deploy: `sudo site-deploy`. It prints `release <sha> is live`.
3. Check locally: `curl -s localhost:4000/healthz`.

### 5. Cloudflare settings

- SSL/TLS → Overview: **Full (strict)**.
- SSL/TLS → Origin Server: **Authenticated Origin Pulls** on. Turn it on
  before the cutover: the new nginx refuses Cloudflare without it, and an
  origin that does not ask for a client certificate (the old server) simply
  ignores it.
- SSL/TLS → Edge Certificates: **Always Use HTTPS** on.

## Cutover from the current instance

1. Build the new server and deploy to it. On the server,
   `curl -s localhost:4000/healthz` and `sudo nginx -t` should both pass.
2. Turn on Authenticated Origin Pulls and confirm the current site still loads.
3. EC2 → Elastic IPs → select the site's address → **Associate** it with the
   new instance (allow reassociation). Traffic moves within seconds and DNS
   does not change. **Rollback:** associate it back with the old instance.
4. Check the site, then watch it for a few days (Uptime workflow,
   `journalctl -u site`).
5. Terminate the old instance and delete its EBS volume and any snapshots.
   The Elastic IP stays with the new instance.

## Day to day

- **Deploy:** merge to `main`. When CI passes, a release appears under the
  repo's Releases. Then, in a Session Manager shell: `sudo site-deploy`.
- **Roll back:** `sudo site-activate --list` shows installed releases;
  `sudo site-activate <sha>` switches instantly. For an older release that
  is no longer installed: `sudo site-deploy release-<sha7>`.
- **Verify a release's provenance** (optional, from your machine):
  `gh attestation verify server-amd64 --repo BrandonDHaskell/BrandonDHaskell-React-Site`.
- **Logs:** `journalctl -u site -f`, `journalctl -u nginx`,
  `/var/log/nginx/access.log`.
- **Configuration and secrets:** edit `/etc/site/site.env`, then
  `sudo systemctl restart site`. Real values never go in the repo.
- **Changing server config:** edit the files in `deploy/` and merge. Once
  the release is published, fetch and run its `bootstrap.sh` as in step 3.
  It only rewrites files that changed.
- **Updates:** unattended-upgrades applies Debian security updates daily and
  reboots at 09:30 UTC when a kernel update requires it. The site and nginx
  start on boot.
- **Monitoring:** the Uptime workflow probes the site every 30 minutes and
  GitHub emails on failure. GitHub pauses scheduled workflows after 60 days
  without repository activity.
- **Cloudflare IP ranges:** `cloudflare-ips.timer` refreshes nginx's list
  weekly and keeps the old one if a download looks wrong. The security
  group's 443 rules are manual; Cloudflare rarely changes its ranges, and
  AOP still protects the origin if they drift.

## Testing on the Pi 5

`dist/bootstrap.sh` also runs on Debian on the Pi 5 (arm64). It skips the
Session Manager agent off EC2, and `site-deploy` picks the arm64 binary
automatically. Use a separate origin certificate or test with
`ssl_verify_client optional`.
