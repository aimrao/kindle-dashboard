# SSH access to the Kindle

KOReader includes an SSH server (dropbear) on port **2222**. The scripts use it to deploy the plugin, take screenshots and debug.

## Files and settings

| What | Where |
| --- | --- |
| Kindle address | `KINDLE_HOST` in `.env` (git-ignored; copy `.env.example`) |
| Private key | `~/.ssh/kindle_dashboard_ed25519` (`KINDLE_KEY`). Never commit it |
| Pinned host key | `~/.ssh/kindle_dashboard_known_hosts`, under the alias `kindle-dashboard`, so it still matches when the Kindle's IP changes |
| Authorised keys on the Kindle | `/mnt/us/koreader/settings/SSH/authorized_keys` |
| KOReader → Network → SSH server | **Login with key only** ticked; *Login without password* unticked |

## First-time setup (or a new computer)

1. **(Kindle)** KOReader → gear → Network → Wi-Fi on → SSH server → tick **Login without password** → start it. Put the IP it shows in `.env`.
2. `scripts/setup-ssh.sh`: creates the key if missing, pins the host key, authorises the key, checks key login.
3. **(Kindle)** Untick *Login without password*, tick **Login with key only**, restart the SSH server.
4. `scripts/setup-ssh.sh --verify`: confirms key login works and password-less login is refused.

To add a second computer without password-less login: copy its public key from an authorised one, e.g. `scripts/kindle-ssh.sh 'cat >> /mnt/us/koreader/settings/SSH/authorized_keys' < other.pub`.

Never leave *Login without password* on: anyone on the same Wi-Fi could log in as root.

## Everyday use

```bash
scripts/kindle-ssh.sh                      # interactive shell
scripts/kindle-ssh.sh 'df -h /mnt/us'      # one command
scripts/deploy.sh                          # copy the plugin (then restart KOReader on the Kindle)
scripts/screenshot.sh                      # what's on screen now
```

If a script says it can't reach the Kindle, check three things:
- KOReader's SSH server is running.
- The Kindle is on Wi-Fi.
- `KINDLE_HOST` is current; the IP can change after a router restart.

## SSH and the dashboard's Wi-Fi saving

With **Turn Wi-Fi off between updates** on (the default), the dashboard switches Wi-Fi off after each update, *unless* KOReader's SSH server is running. Then it leaves Wi-Fi on so your session isn't cut. Sleep mode likewise never naps while the SSH server runs. Stop the SSH server when you're done to get the battery savings back. To start SSH while the dashboard is open, close the dashboard first (gear → Close dashboard).
