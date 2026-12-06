#!/usr/bin/env bash

set -euo pipefail

REPO_URL="https://github.com/wedops/vm.git"
DEST="/opt/wedops-vm"

fancy_echo() {
  local fmt="$1"; shift
  printf "\n\033[1;34m==>\033[0m \033[1m$fmt\033[0m\n" "$@"
}

if [ "$(uname -s)" != "Linux" ] || ! grep -qi ubuntu /etc/os-release 2>/dev/null; then
  echo "This bootstrap targets Ubuntu (24.04 LTS)." >&2
  exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root." >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

if ! command -v git >/dev/null 2>&1; then
  fancy_echo "Installing git…"
  apt-get update -qq
  apt-get install -y -qq git
fi

if [ -d "$DEST/.git" ]; then
  fancy_echo "Updating existing checkout at %s…" "$DEST"
  git -C "$DEST" pull --ff-only
else
  fancy_echo "Cloning %s into %s…" "$REPO_URL" "$DEST"
  git clone "$REPO_URL" "$DEST"
fi

fancy_echo "Running ./ubuntu…"
exec "$DEST/ubuntu"
