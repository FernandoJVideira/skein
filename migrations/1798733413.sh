#!/usr/bin/env bash
set -euo pipefail

# skein-core reads OpenCode's usage from its database with the sqlite3 program.
if command -v dnf >/dev/null; then
  sudo dnf install -y sqlite || true
else
  sudo pacman -S --needed --noconfirm sqlite || true
fi
