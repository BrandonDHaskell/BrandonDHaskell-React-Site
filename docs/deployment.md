# Deployment

Production is one Go binary (the client build is embedded in it) on a
Lightsail IPv6-only instance, reached only through a Cloudflare Tunnel. It
costs $3.50/month: the instance has no public IPv4 address and no open
inbound ports, so there is no Elastic IP, nginx, origin certificate or
firewall allowlist to pay for or maintain.

```text
visitor ──HTTPS──▶ Cloudflare edge ◀──outbound tunnel── cloudflared ──▶ Go server
                         ▲                              (on the instance)  127.0.0.1:4000
GitHub Actions ──SSH via Access + service token──┘
```

- **Web traffic:** Cloudflare terminates TLS and sends requests down the
  tunnel to `127.0.0.1:4000`. Nothing else can reach the server, which is
  why it trusts the `CF-Connecting-IP` header for rate limiting.
- **Deploys:** GitHub Actions connects over SSH through the same tunnel,
  authenticated by a Cloudflare Access service token and then an SSH key.
  The deploy user can upload files and run exactly one root command,
  `site-activate`.
- **Releases:** each commit becomes `/opt/site/releases/<sha>/server`, and
  the `/opt/site/current` symlink picks the live one. Switching is atomic,
  and a release that fails its health check is rolled back automatically.

## Layout on the server

| Path | Owner | Purpose |
|---|---|---|
| `/opt/site/releases/<sha>/server` | root | Installed releases (newest 5 kept) |
| `/opt/site/current` | root | Symlink to the live release |
| `/opt/site/incoming/` | deploy | Upload area, emptied by `site-activate` |
| `/etc/site/site.env` | root:site 0640 | Server configuration and future secrets |
| `/var/lib/site/` | site | Working directory and SQLite databases |
| `/var/lib/site-backups/` | root 0700 | Pre-deploy SQLite backups (newest 5 per database) |
| `/etc/cloudflared/tunnel.env` | root 0600 | Tunnel token |
| `/usr/local/sbin/site-activate` | root | Install, switch, health check, roll back |

The files behind these live in [`deploy/`](../deploy). `make bootstrap`
inlines them into one script, `dist/bootstrap.sh`.

## One-time setup

### 1. Cloudflare

1. **Tunnel.** Zero Trust → Networks → Tunnels → Create a tunnel →
   Cloudflared. Name it `site` and copy the token from the install command
   (the long string after `--token`). Skip the connector install; bootstrap
   does it.
2. **Public hostnames** on that tunnel:
   - `new.brandondhaskell.com` → HTTP → `localhost:4000` (for testing before cutover)
   - `ssh.brandondhaskell.com` → SSH → `localhost:22`
3. **Service token.** Zero Trust → Access → Service credentials → Create
   service token, named `github-deploy`. Copy the Client ID and Client Secret
   (the secret is shown once).
4. **Access application.** Zero Trust → Access → Applications → Add →
   Self-hosted, domain `ssh.brandondhaskell.com`, with two policies:
   - Action **Service Auth**, include the `github-deploy` service token
   - Action **Allow**, include your email address, for your own
     `cloudflared access ssh` sessions
5. **API token** for cache purges. My Profile → API Tokens → Create Token →
   Custom: permission Zone / Cache Purge / Purge, zone resources limited to
   `brandondhaskell.com`. Also note the zone ID from the zone's Overview page.
6. Optional: a Cache Rule that makes HTML eligible for the edge cache
   (hostname is the apex or `www`, path does not start with `/api/` and is
   not `/healthz`; Edge TTL "ignore cache-control header", a day). The deploy
   purges the cache, so visitors still see new releases at once, and the
   origin then serves almost nothing.

### 2. Lightsail instance

1. Create instance → Linux/Unix → OS Only → **Debian**, newest version
   offered for IPv6-only plans (the docs list Debian 12; choose 13 if the
   console offers it) → Networking: **IPv6-only** → the $3.50 plan. Use or
   create an SSH key pair for the `admin` user.
2. Create a deploy key on your machine. It is only ever used by GitHub:

   ```bash
   ssh-keygen -t ed25519 -N '' -C github-deploy -f ~/.ssh/site-deploy
   ```

3. Build and copy the bootstrap script, then run it with a terminal so it
   can prompt for the tunnel token:

   ```bash
   make bootstrap
   scp -6 dist/bootstrap.sh admin@[INSTANCE_IPV6]:
   ssh -6 -t admin@INSTANCE_IPV6 "sudo DEPLOY_PUBKEY='$(cat ~/.ssh/site-deploy.pub)' bash bootstrap.sh"
   ```

   This needs IPv6 on your network. Without it, try Lightsail's browser SSH
   (AWS has announced support for IPv6-only instances, though one docs page
   still says otherwise) and paste the script into a file there. As a last
   resort, paste `export DEPLOY_PUBKEY='...'`, `export TUNNEL_TOKEN='...'`
   and the script into the instance's launch script field at creation, then
   **refresh the tunnel token** in the dashboard once you are in, because
   launch scripts are stored as instance user data.

### 3. After bootstrap

1. The tunnel shows **Healthy** in the dashboard.
2. Set up your own SSH through the tunnel by adding this to `~/.ssh/config`
   (the first connection opens a browser for the Access login):

   ```text
   Host site
     HostName ssh.brandondhaskell.com
     User admin
     ProxyCommand cloudflared access ssh --hostname %h
   ```

3. Once `ssh site` works, open the instance's Networking tab in Lightsail and
   **delete every IPv6 firewall rule** (the defaults allow 22 and 80). The
   tunnel connects outbound, so nothing inbound is needed.
4. Record the host key for CI:

   ```bash
   echo "ssh.brandondhaskell.com $(ssh site cat /etc/ssh/ssh_host_ed25519_key.pub | cut -d' ' -f1,2)"
   ```

### 4. GitHub

In Settings → Environments → **production**:

- **Deployment branches:** Selected branches, `main` only.
- **Required reviewers:** remove them for fully automatic deploys, or keep
  them to approve each one.
- **Secrets:**

  | Name | Value |
  |---|---|
  | `DEPLOY_SSH_KEY` | Contents of `~/.ssh/site-deploy` (the private key) |
  | `DEPLOY_KNOWN_HOSTS` | The line printed in step 3.4 |
  | `CF_ACCESS_CLIENT_ID` | Service token Client ID |
  | `CF_ACCESS_CLIENT_SECRET` | Service token Client Secret |
  | `CF_API_TOKEN` | Cache purge API token |

- **Variables:**

  | Name | Value |
  |---|---|
  | `DEPLOY_SSH_HOSTNAME` | `ssh.brandondhaskell.com` |
  | `CF_ZONE_ID` | Zone ID from the Cloudflare Overview page |
  | `DEPLOY_GOARCH` | Optional, defaults to `amd64` (`arm64` for a Graviton or Pi host) |

- Delete the old `DEPLOY_HOST` secret and `DEPLOY_USER` variable.

Then delete `~/.ssh/site-deploy` from your machine if you like; a lost key
is replaced by generating a new one and re-running bootstrap with it.

## Cutover from EC2

1. Run **Deploy** by hand (Actions → Deploy → Run workflow, ref `main`) and
   check `https://new.brandondhaskell.com`. The workflow's final check hits
   the apex, which still points at EC2 at this point, so that step only
   proves the old server is up.
2. In Cloudflare DNS, replace the apex and `www` A records with proxied
   CNAMEs to `<TUNNEL_ID>.cfargotunnel.com` (or delete them and add the two
   hostnames to the tunnel, which creates the records). Write down the old
   Elastic IP first: restoring the A records is the rollback.
3. Watch for a few days (the Uptime workflow, `journalctl -u site`).
4. Decommission EC2. Each step stops a charge:
   - Terminate the instance.
   - **Release the Elastic IP.** An unattached Elastic IP is still billed.
   - Delete leftover EBS volumes and snapshots.
   - Remove the `new.brandondhaskell.com` hostname.

## Day to day

- **Deploy:** merge to `main`. CI runs, then Deploy ships the commit if CI passed.
- **Roll back:** Actions → Deploy → Run workflow with an older commit SHA.
  That release is rebuilt and activated. On the server,
  `sudo site-activate <sha>` reuses an installed release instantly, and
  `sudo site-activate --list` shows what is installed.
- **Logs:** `journalctl -u site -f`, `journalctl -u cloudflared`.
- **Configuration and secrets:** edit `/etc/site/site.env`, then
  `sudo systemctl restart site`. Never commit real values; the template is
  [`deploy/site.env.example`](../deploy/site.env.example).
- **Updating units or `site-activate`:** change the files in `deploy/`,
  `make bootstrap`, copy `dist/bootstrap.sh` up and re-run it. It only
  rewrites files that changed and keeps `site.env` and the tunnel token.
- **OS updates:** unattended-upgrades applies Debian security updates and
  new cloudflared releases daily, and reboots at 09:30 UTC when a kernel
  update needs it.
- **Monitoring:** the Uptime workflow probes the site every 30 minutes and
  GitHub emails on failure. GitHub pauses scheduled workflows after 60 days
  without repository activity.

## Emergency access

If the tunnel is down, SSH through it is down too. In order of preference:

1. Lightsail browser SSH, if it works for IPv6-only instances in your region.
2. Temporarily add an IPv6 firewall rule for port 22 limited to your own
   IPv6 address, connect as `admin`, and delete the rule afterwards.
3. Rebuild: the server holds no state except SQLite databases and
   `site.env`, so a new instance plus bootstrap plus a deploy restores it.
   Once the site stores data that matters, copy backups off the instance
   (Cloudflare R2 or S3) so a rebuild does not lose them.

## Testing the setup on the Pi 5

`dist/bootstrap.sh` works on any Debian 12 or 13 host, including the Pi 5
(arm64). Use a separate tunnel and hostnames, and set `DEPLOY_GOARCH=arm64`
in a second GitHub environment if you want CI to deploy there.
