#!/usr/bin/env bash
set -euo pipefail

# The current theme is a copy: apply it again to get the theme files Skein changed. The wallpaper stays.
current_theme="$("$SKEIN_PATH/libexec/skein-theme-current" 2>/dev/null || true)"

if [[ -n $current_theme ]] &&
  SKEIN_THEME_SKIP_BACKGROUND=1 "$SKEIN_PATH/libexec/skein-theme-set" "$current_theme"; then
  echo "Reapplied current theme: $current_theme"
else
  echo "Warning: the current theme was not reapplied. Pick a theme to get its new look." >&2
fi
