#!/usr/bin/env bash
set -euo pipefail

# skein-xwayland-primary tells X11 apps which monitor is the main one, and needs xrandr for it.
if command -v dnf >/dev/null; then
  sudo dnf install -y xrandr || true
else
  sudo pacman -S --needed --noconfirm xorg-xrandr || true
fi
