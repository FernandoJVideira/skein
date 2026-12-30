#!/usr/bin/env bash
set -euo pipefail

# SDL programs choose their video driver themselves: forcing Wayland kept native OpenGL games on the
# card that draws the desktop. Only the line Skein wrote is removed.
env_file="$HOME/.config/uwsm/env"
line='export SDL_VIDEODRIVER="wayland"'

# A link or a read-only file belongs to whatever manages it
if [[ -f $env_file && -w $env_file && ! -L $env_file ]] && grep -qxF "$line" "$env_file"; then
  sed -i "/^$line\$/d" "$env_file"
  skein-state set relaunch-required
  echo "Games can use another graphics card after you log out and back in."
fi
