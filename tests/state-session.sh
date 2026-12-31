#!/usr/bin/env bash

# The part of tests/check.sh that runs as a normal user with an empty home: uses Skein the way a person
# does, from a read-only copy, and looks at what it leaves behind.

set -eo pipefail
package="$1"
skein="$HOME/.local/share/skein"
fail() { echo "  $*" >&2; exit 1; }

touch "$package/version" 2>/dev/null && fail "the copy of Skein is not read-only"

# What the installer copies
(
  set -e
  export SKEIN_PATH="$skein"
  for part in config/config config/branding config/skein-toggles config/nautilus-python packaging/icons; do
    source "$skein/install/$part.sh"
  done
)

# Twice, because the second change replaces what the first one left
export XDG_RUNTIME_DIR="$HOME/run"
mkdir -m 700 "$XDG_RUNTIME_DIR"
for theme in gruvbox nord gruvbox; do
  "$skein/libexec/skein-theme-set" "$theme" || fail "the theme does not change to $theme"
  [[ "$(<"$HOME/.config/skein/current/theme.name")" == "$theme" ]] || fail "$theme is not the current theme"
  cmp "$package/themes/$theme/colors.toml" "$HOME/.config/skein/current/theme/colors.toml" || fail "the colors are not those of $theme"
done

# Your own version of a theme goes over Skein's
mkdir -p "$HOME/.config/skein/themes/nord"
echo '# mine' | cat "$package/themes/nord/colors.toml" - >"$HOME/.config/skein/themes/nord/colors.toml"
"$skein/libexec/skein-theme-set" nord || fail "a theme with changes of your own does not apply"
grep -q '^# mine' "$HOME/.config/skein/current/theme/colors.toml" || fail "your own colors are ignored"

# A default can be edited, and put back, also when the file was gone
rm "$HOME/.config/hypr/looknfeel.lua"
"$skein/libexec/skein-refresh-config" hypr/looknfeel.lua
for _ in 1 2; do
  echo '-- mine' >>"$HOME/.config/hypr/looknfeel.lua" || fail "a default cannot be edited"
  "$skein/libexec/skein-refresh-config" hypr/looknfeel.lua >/dev/null
  cmp "$package/config/hypr/looknfeel.lua" "$HOME/.config/hypr/looknfeel.lua" || fail "a default is not put back"
done
SKEIN_PATH="$skein" "$skein/libexec/skein-hyprland-toggle" flags on

# Settings that name one of Skein's programs must still work after an update moves the package
settings="$HOME/.claude/settings.json"
hook="$skein/libexec/agents/skein-claude-statusline"
command_is() { [[ "$(jq -r '.statusLine.command' "$settings")" == "$1" ]] || fail "Claude's status line is $(jq -c .statusLine "$settings")"; }
"$package/libexec/agents/skein-agents-setup" claude
command_is "$hook"
jq '.statusLine.command = "/old/package/libexec/agents/skein-claude-statusline"' "$settings" >"$settings.new"
mv "$settings.new" "$settings"
"$skein/libexec/agents/skein-agents-setup" claude # repairs it, and still knows what was there before
command_is "$hook"
"$skein/libexec/agents/skein-agents-setup" claude --remove
command_is my-status-line
"$package/libexec/skein-share-picker" enable
wait

# A machine with no lists, Flatpak or Cargo still gets a whole state, and no update button before or after
button_is_hidden() { # <alt>
  SKEIN_REBOOT_REQUIRED_FILE="$HOME/none" "$skein/libexec/waybar/skein-waybar-update" |
    jq -e --arg alt "$1" '.alt == $alt and .text == ""' >/dev/null || fail "the update button shows when it is $1"
}
button_is_hidden unchecked
(
  set -euo pipefail
  export SKEIN_ROOT="$skein"
  source "$skein/lib/common/init.sh"
  source "$skein/lib/distro.sh"
  source "$skein/lib/update.sh"
  update_dirs_init
  update_write_state
  jq -e '[.updates.dnf, .updates.flatpak, .updates.cargo, .updates.firmware] | all(.items == [])' \
    "$SKEIN_UPDATE_STATE_FILE" >/dev/null
  has_cmd() { return 1; }
  distro_updates() { return 2; }
  update_collect_packages
  update_collect_cargo
  update_collect_flatpak
  update_write_state
  jq -e '.meta.with_errors == false and
    ([.updates.dnf, .updates.flatpak, .updates.cargo] | all(.status == "unavailable"))' \
    "$SKEIN_UPDATE_STATE_FILE" >/dev/null
) || fail "the update state is wrong without lists and tools"
button_is_hidden updated

if grep -rIlF "$package" "$HOME"; then fail "these files name the package's own folder"; fi
if find "$HOME" -type l -lname "$package*" ! -path "$skein" | grep .; then fail "these links go to the package's own folder"; fi
if find "$HOME" ! -type l ! -perm -u+w | grep .; then fail "these copies are read-only"; fi
