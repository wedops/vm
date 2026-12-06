# vm

Set up a fresh Ubuntu 24.04 VM as a [wedops](https://github.com/wedops) Dokku host in one command — the VM counterpart to [`laptop`](https://github.com/wedops/laptop).

## Install

On a fresh droplet, as root:

```bash
curl -fsSL https://weddingoperatingsystems.com/vm.sh | bash
```

It's safe to run more than once — every step checks before it acts, so re-running on a configured host is close to a no-op. Takes about ten minutes on a 1 vCPU droplet, most of it the OpenSSH build and the Dokku bootstrap.

## What it does

- Installs the system dependencies in [`Aptfile`](Aptfile) — `ufw`, `fail2ban`, `unattended-upgrades`, `jq`, `htop`, `ncdu`, `sysstat`, plus what the OpenSSH build needs
- Creates a **swap file** (2× RAM, capped at 4 GB) if the box has none — a 1 GB droplet cannot finish a herokuish Node build without it; `npm install` gets OOM-killed halfway through
- **Hardens SSH** — keys only, no passwords, root login key-only (`prohibit-password`, since the deploy scripts `ssh` in as root to run `dokku ps:rebuild`)
- Swaps in **post-quantum SSH** — builds signed OpenSSH 10.6 from source and runs it instead of Ubuntu's 9.6 ([below](#post-quantum-ssh))
- **Firewall** — deny inbound, allow rate-limited SSH plus 80/443, nothing else
- Enables **unattended security upgrades**
- **Caps the systemd journal** at 200 MB and deletes journals orphaned by a previous machine-id
- Installs **Dokku** (pinned to `v0.38.5`, which also installs Docker) plus the **postgres**, **redis**, and **letsencrypt** plugins, sets the global ACME email, and adds the nightly renewal cron job
- Turns on Docker **live-restore**, so app containers keep running when an upgrade restarts `dockerd`
- Installs the **disk housekeeping** below

Everything is driven by files in [`files/`](files), installed to their system locations. Nothing is generated at runtime, so what's in the repo is what's on the box.

## Post-quantum SSH

Ubuntu 24.04's OpenSSH 9.6 has no post-quantum signatures and no ML-KEM. OpenSSH 10.6 has both, so the script builds it — the release tarball is checked against a pinned SHA-256 *and* its signature before anything compiles — into `/opt/openssh-<version>`, points `/opt/openssh` at it, and has `ssh.service` run it through a systemd drop-in. Ubuntu's sshd stays installed as the fallback.

What the box then offers:

- **Key exchange:** ML-KEM hybrid (`mlkem768x25519-sha256`) first, so recorded sessions can't be decrypted later; nothing on NIST P-256
- **Host keys:** a new `ssh-mldsa44-ed25519` key, plus the existing Ed25519 and RSA keys so `known_hosts` entries keep verifying; the ECDSA (P-256) key is no longer offered
- **Logins:** `ssh-mldsa44-ed25519` keys work alongside Ed25519 and RSA ones

The switch-over checks itself: it logs in to the new daemon with a throwaway ML-DSA key, forcing ML-KEM and the ML-DSA host key, and rolls back to Ubuntu's sshd if that fails. Your own session survives the restart.

| File | |
|---|---|
| `/etc/ssh-pq/sshd_config` | The config the new sshd reads ([`files/sshd_config`](files/sshd_config)). Ubuntu's `/etc/ssh/sshd_config` is ignored unless you roll back |
| `/etc/systemd/system/ssh.service.d/10-openssh-pq.conf` | Points `ssh.service` at `/opt/openssh` — overriding the stock unit means apt upgrades of `openssh-server` restart this daemon rather than fight it for port 22 |
| `/usr/local/sbin/ssh-pq-rollback` | Back to Ubuntu's sshd (and socket activation, if the box had it) |
| `/usr/local/bin/ssh-keygen` | Points at 10.6, because Dokku validates `authorized_keys` with the first `ssh-keygen` on `PATH` and 9.6 can't parse ML-DSA keys |

**apt doesn't patch it.** When OpenSSH ships a security release, bump `OPENSSH_VERSION` and `OPENSSH_SHA256` in [`ubuntu`](ubuntu) and re-run: it builds alongside the old version, flips `/opt/openssh`, and restarts with the same self-check.

**Clients:** ML-DSA keys need OpenSSH 10.6+ on your side too (`brew install openssh` on a Mac — macOS's own `/usr/bin/ssh` is older). Generate one with `ssh-keygen -t mldsa44-ed25519`. Password managers' SSH agents don't serve ML-DSA keys yet, so keep it as a file for now.

## Disk housekeeping

The single most common way one of these boxes falls over is running out of disk — dead build cache and superseded app images accumulate until a deploy fails at 100% full. Three layers:

| Piece | When | What it does |
|---|---|---|
| `/usr/local/bin/cleanup` | manually | The heavy pass: stops stale Dokku containers, vacuums the journal, `docker system prune -af --volumes`, drops disabled snap revisions, `apt clean` |
| `disk-cleanup.timer` | nightly, 04:00 | Runs the heavy pass (±30 min jitter, `Persistent=true` so a powered-off box catches up) |
| `disk-cleanup` Dokku plugin | every deploy | A **light** prune — `docker image prune` limited to images older than 24h. Escalates to the heavy pass only if the disk is over 80% |

The post-deploy hook stays light on purpose: the heavy pass drops the herokuish build cache, and doing that after every deploy would make every deploy a cold build. Letting it escalate past 80% means the box heals itself before a deploy can hit a full disk.

Check on it:

```bash
systemctl list-timers disk-cleanup.timer     # when it next runs
journalctl -u disk-cleanup.service           # what it did
dokku plugin:trigger post-deploy myapp       # exercise the hook without deploying
```

> `docker system prune --volumes` is safe on a Dokku host **as configured here**: the only Docker volumes are herokuish build caches, and Dokku's Postgres/Redis data lives in bind mounts under `/var/lib/dokku/services/`. If you ever attach a real Docker volume to an app, revisit that flag.

## Tunables

All optional, all environment variables:

```bash
DOKKU_TAG=v0.38.5 LETSENCRYPT_EMAIL=ops@example.com SWAP_SIZE=2G ./ubuntu
```

| Variable | Default | |
|---|---|---|
| `DOKKU_TAG` | `v0.38.5` | Pinned deliberately — bump it when you've tested the upgrade, don't track latest |
| `LETSENCRYPT_EMAIL` | `hello@peterbsmith.com` | ACME registration address |
| `SWAP_SIZE` | 2× RAM, max 4 GB | e.g. `4G`. Ignored if swap already exists |
| `SSH_PORT` | `22` | Which port sshd listens on and the firewall opens |
| `OPENSSH_VERSION` | `10.6p2` | Portable OpenSSH release to build. Bump together with `OPENSSH_SHA256` |
| `OPENSSH_SHA256` | *(pinned)* | SHA-256 of that release's tarball |

## After provisioning

```bash
dokku ssh-keys:add <name> < key.pub        # Ed25519, RSA, or ssh-mldsa44-ed25519

dokku apps:create myapp
dokku postgres:create myapp-db && dokku postgres:link myapp-db myapp
dokku domains:set myapp app.example.com
dokku letsencrypt:enable myapp
```

Then from your laptop: `git remote add dokku dokku@<host>:myapp && git push dokku main`.

## Customizing

`Aptfile` is the source of truth for what a host needs — add a line, re-run, done. Keep each entry's trailing comment honest.

## Notes for hosts set up by hand

This package was written from an audit of an existing Dokku host, and corrects three things that tend to accumulate on one provisioned by hand over the years:

- **Docker's API ports (2375/2376) stay closed.** Older Dokku setup guides had you open them. The daemon API is unauthenticated — reachable means root. Dokku never needs it; deploys go over SSH. The script closes them if it finds them open.
- **`fail2ban` is installed.** Without it a public droplet's journal fills with SSH brute-force records, which is both noise and disk.
- **Swap is created once, or not at all.** Separate setup passes tend to leave a box with two swap files. The script skips swap entirely if any is already active, so re-running can't stack another.
