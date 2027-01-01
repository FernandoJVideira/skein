#!/usr/bin/env bash
set -euo pipefail

# New computers get fewer shortcuts. This one keeps them all.
bindings="$HOME/.config/hypr/bindings.lua"
line='require("default.hypr.bindings.extra")'
if [[ -f $bindings ]] && ! grep -qxF "$line" "$bindings"; then
  backup="$bindings.bak.$(date +%s)"
  # Written through the file, not renamed over it, so a link stays a link. A full disk would empty it.
  if cp "$bindings" "$backup"; then
    rest=$(cat "$bindings" && echo x) && printf '%s\n%s' "$line" "${rest%x}" >"$bindings" ||
      echo "Warning: add '$line' to $bindings to keep your shortcuts. Your old file is $backup." >&2
  else
    rm -f "$backup"
    echo "Warning: $bindings could not be backed up. Add '$line' to it to keep your shortcuts." >&2
  fi
fi

# Search does sums with qalc. A failure must not hold back later migrations.
if ! command -v qalc >/dev/null; then
  if command -v dnf >/dev/null; then
    sudo dnf install -y qalculate
  else
    sudo pacman -S --needed --noconfirm libqalculate
  fi || echo "Warning: qalc was not installed, so search does no sums." >&2
fi

"$SKEIN_PATH/libexec/skein-refresh-bar" ||
  echo "Warning: the bar was not refreshed. Run 'skein-exec skein-refresh-bar' from the desktop." >&2
