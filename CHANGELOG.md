# Changelog — @wedops/vm

Generated from the monorepo git history.

## 0.2.0
- Renamed from `@wedops/server` (repo `wedops/server`, `/server.sh`) to `@wedops/vm` (`wedops/vm`, `/vm.sh`); the script is now `./ubuntu`, parallel to `laptop/mac`.
- Post-quantum SSH: builds signed OpenSSH 10.6p2 from source into `/opt/openssh`, runs it from `ssh.service` via a drop-in (ML-KEM hybrid key exchange, ML-DSA host key and `ssh-mldsa44-ed25519` logins, nothing on NIST P-256), verifies itself with a throwaway ML-DSA login and rolls back to Ubuntu's sshd if that fails. `ssh-pq-rollback` undoes it by hand.
- Targets Ubuntu 24.04; Dokku pinned to v0.38.5; Docker `live-restore` enabled.
- Fixed a re-run bug where an installed Dokku plugin could look missing (grep -q under pipefail) and get reinstalled.
- fail2ban's sshd jail now sees failed logins: it watched `sshd.service` / `sshd`, but Ubuntu's unit is `ssh.service` and OpenSSH 10.x logs as `sshd-session` / `sshd-auth`, so it never banned anyone.
- Tested on a fresh GCP Ubuntu 24.04 VM: a clean first run, and a second run that skips everything. Dokku's own apt upgrades move it past the `DOKKU_TAG` pin (0.38.5 → 0.38.34).

## 0.1.0
- New package: fresh-Ubuntu bootstrap for a Dokku host (Dokku + postgres/redis/letsencrypt plugins, swap, SSH hardening, firewall, journal cap, disk housekeeping); idempotent and safe to re-run.
