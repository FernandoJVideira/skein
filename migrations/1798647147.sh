#!/usr/bin/env bash
set -euo pipefail

# Skein's shell draws the wallpaper itself now, instead of Hyprpaper. Most wallpapers are WebP, which
# Qt only reads with an extra package.
# A failure leaves the migration pending, so the next update tries it again. Without the package nothing
# may change: Hyprpaper would be gone and the shell could not show the picture.
if command -v dnf >/dev/null; then
  sudo dnf install -y qt6-qtimageformats || {
    echo "Could not install qt6-qtimageformats. Run 'sudo dnf install qt6-qtimageformats', then 'skeinctl update' again." >&2
    exit 1
  }
else
  sudo pacman -S --needed --noconfirm qt6-imageformats || {
    echo "Could not install qt6-imageformats; your package list may be old. Run 'sudo pacman -Syu qt6-imageformats', then 'skeinctl update' again." >&2
    exit 1
  }
fi

skein-refresh-config systemd/user/skein-session.target
systemctl --user daemon-reload || true

# Hyprpaper keeps the wallpaper up until the shell can draw it
if skein-refresh-bar; then
  systemctl --user stop hyprpaper.service 2>/dev/null || true
  if systemctl --user is-enabled --quiet hyprpaper.service 2>/dev/null; then
    systemctl --user disable hyprpaper.service || true
  fi
  rm -f "$HOME/.config/systemd/user/hyprpaper.service.d/skein.conf"
  rmdir "$HOME/.config/systemd/user/hyprpaper.service.d" 2>/dev/null || true
  systemctl --user daemon-reload || true
else
  echo "Could not restart the shell, so Hyprpaper was left running. Run 'skeinctl update' again from the desktop." >&2
  exit 1
fi
