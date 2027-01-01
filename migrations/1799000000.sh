#!/usr/bin/env bash
set -euo pipefail

# Skein ships a cursor theme. A cursor you chose yourself stays.
theme="$HOME/.local/share/icons/capitaine-cursors"
env_file="$HOME/.config/uwsm/env"
# A line that is not a comment and names a cursor theme
names_theme='^[[:space:]]*([^#[:space:]].*)?XCURSOR_THEME'

# A link belongs to whatever manages it
if [[ ! -L $theme ]]; then
  rm -rf "$theme"
  mkdir -p "${theme%/*}"
  cp -R "$SKEIN_PATH/default/cursors/capitaine-cursors" "$theme"
fi

named="$(grep -E "$names_theme" "$env_file" 2>/dev/null || true)"
gtk="$(gsettings get org.gnome.desktop.interface cursor-theme 2>/dev/null || true)"
# A GTK cursor you picked is a choice too
case $gtk in
"" | "''" | "'Adwaita'" | "'capitaine-cursors'") picked= ;;
*) picked=1 ;;
esac

# A link or a read-only file belongs to whatever manages it
if [[ -z $named && -z $picked && -f $env_file && -w $env_file && ! -L $env_file ]]; then
  cp -p "$env_file" "$env_file.skein-new"
  awk -v line='export XCURSOR_THEME=capitaine-cursors' '
    { print }
    !done && /^[[:space:]]*(export[[:space:]]+)?XCURSOR_SIZE=/ { print line; done = 1 }
    END { if (!done) print line }
  ' "$env_file" >"$env_file.skein-new"
  mv "$env_file.skein-new" "$env_file"
  skein-state set relaunch-required
  echo "The new cursor shows after you log out and back in."
fi

if [[ -z $(grep -v capitaine-cursors <<<"$named" || true) ]] &&
  [[ $gtk == "'Adwaita'" ]]; then
  gsettings set org.gnome.desktop.interface cursor-theme capitaine-cursors ||
    echo "Warning: the cursor of GTK apps was not changed." >&2
fi

"$SKEIN_PATH/libexec/skein-greeter" upgrade ||
  echo "Warning: the login screen was not updated. Run 'skein-exec skein-greeter upgrade' later." >&2
