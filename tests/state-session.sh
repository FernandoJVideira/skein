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

# Files only: a new copy without a session, the same name and wallpaper, and no hook
current="$HOME/.config/skein/current"
mkdir -p "$HOME/.config/skein/hooks"
# Marks only for this switch: the one before may still be running its hooks
# shellcheck disable=SC2016
echo '[ -z "$SKEIN_THEME_FILES_ONLY" ] || touch "$HOME/hook-ran"' >"$HOME/.config/skein/hooks/theme-set"
touch "$HOME/my-wallpaper"
ln -sfn "$HOME/my-wallpaper" "$current/background"
echo old >"$current/theme/colors.toml"
# cat waits for anything the switch leaves running
env -u XDG_RUNTIME_DIR -u DBUS_SESSION_BUS_ADDRESS -u WAYLAND_DISPLAY SKEIN_THEME_FILES_ONLY=1 \
  "$skein/libexec/skein-theme-set" nord | cat || fail "files only needs a session"
cmp "$HOME/.config/skein/themes/nord/colors.toml" "$current/theme/colors.toml" || fail "files only leaves the old files"
[[ $(<"$current/theme.name") == nord ]] || fail "files only changes the theme's name"
[[ $(readlink "$current/background") == "$HOME/my-wallpaper" ]] || fail "files only changes the wallpaper"
[[ ! -e $HOME/hook-ran ]] || fail "files only runs hooks"
# A wallpaper the new copy no longer has gives way to the theme's first
ln -sfn "$current/theme/backgrounds/gone" "$current/background"
SKEIN_THEME_FILES_ONLY=1 "$skein/libexec/skein-theme-set" nord || fail "files only fails on a lost wallpaper"
first="$(find "$current/theme/backgrounds" -maxdepth 1 -type f | sort | head -n 1)"
[[ -n $first && $(readlink "$current/background") == "$first" ]] || fail "files only leaves a lost wallpaper"
rm "$HOME/.config/skein/hooks/theme-set" "$current/background" "$HOME/my-wallpaper"

# The switcher gets a theme's colours only when all six are usable
mkdir "$HOME/.config/skein/themes/broken"
sed 's/^red *=.*/red = "crimson"/' "$package/themes/nord/colors.toml" >"$HOME/.config/skein/themes/broken/colors.toml"
"$skein/libexec/skein-themes-data" | jq -e '
  (map({key: .name, value: .}) | from_entries) as $themes |
  ($themes.nord.colors | length == 6 and all(.[]; test("^#[0-9A-Fa-f]{6}$"))) and
  ($themes.broken | . != null and (has("colors") | not))' >/dev/null || fail "the switcher gets the wrong colours"
rm -r "$HOME/.config/skein/themes/broken"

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

# The animation speed keeps the other settings, also when there were none, and reaches Hyprland and GTK apps
shell_json="$HOME/.config/skein/shell.json"
flag="$HOME/.local/state/skein/toggles/hypr/reduce-motion.lua"
word_file="$HOME/.local/state/skein/motion"
mkdir "$HOME/motion-stubs"
printf '#!/bin/sh\necho "$@" >>"$HOME/motion.log"\n' >"$HOME/motion-stubs/gsettings"
printf '#!/bin/sh\ncat "$HOME/.local/state/skein/motion" >"$HOME/motion-at-reload"\n' >"$HOME/motion-stubs/hyprctl"
chmod +x "$HOME/motion-stubs/"*
motion() { SKEIN_PATH="$skein" PATH="$HOME/motion-stubs:$PATH" "$skein/libexec/skein-motion" "$@"; }
reduce() { SKEIN_PATH="$skein" PATH="$HOME/motion-stubs:$PATH" "$skein/libexec/skein-reduce-motion" "$@"; }
gtk_is() { [[ $(tail -n 1 "$HOME/motion.log") == "set org.gnome.desktop.interface enable-animations $1" ]]; }
rm -f "$shell_json"
[[ $(motion get) == normal && $(reduce get) == off ]] || fail "motion is not normal without settings"
for word in off fast slow normal; do
  motion "$word" || fail "the speed $word cannot be set"
  [[ $(motion get) == "$word" && $(<"$word_file") == "$word" && $(<"$HOME/motion-at-reload") == "$word" ]] ||
    fail "the speed is not $word when Hyprland reloads"
  if [[ $word == off ]]; then
    [[ -f $flag && $(reduce get) == on ]] && gtk_is false || fail "things still move with Off"
  else
    [[ ! -e $flag && $(reduce get) == off ]] && gtk_is true || fail "nothing moves at $word"
  fi
done
if motion sideways 2>/dev/null; then fail "the speed takes any word"; fi
[[ $(motion get) == normal ]] || fail "a refused word changes the speed"
echo '{"textSize": 14, "reduceMotion": true}' >"$shell_json"
[[ $(motion get) == off && $(reduce get) == on ]] || fail "the old reduceMotion is not read as Off"
motion slow
jq -e '. == {"textSize": 14, "motion": "slow"}' "$shell_json" >/dev/null || fail "the speed loses other settings, or keeps the old one"
"$skein/libexec/skein-menubar" reset
[[ $(motion get) == slow ]] || fail "a menu bar reset changes the speed"
reduce on || fail "the old command does not turn motion off"
[[ $(motion get) == off && -f $flag ]] || fail "the old command does not set Off"
reduce off || fail "the old command does not turn motion on"
[[ $(motion get) == normal && ! -e $flag ]] || fail "the old command does not set Normal"
if reduce sideways 2>/dev/null; then fail "reduce motion takes any word"; fi
printf '#!/bin/sh\nexit 1\n' >"$HOME/motion-stubs/gsettings"
motion off || fail "the speed needs gsettings"
: >"$shell_json"
[[ $(motion get) == normal ]] || fail "an empty shell.json is not Normal"
motion off || fail "motion cannot be set with an empty shell.json"
saved="$(<"$shell_json")"
mkdir "$shell_json.tmp"
if motion fast 2>/dev/null; then fail "a failed save of the speed is not reported"; fi
[[ $(<"$shell_json") == "$saved" && $(<"$word_file") == off ]] || fail "a failed save changes the speed"
rmdir "$shell_json.tmp"
echo '{"textSize": 14,' >"$shell_json"
if motion fast 2>/dev/null; then fail "the speed accepts a broken shell.json"; fi
[[ $(<"$shell_json") == '{"textSize": 14,' && -f $flag && $(<"$word_file") == off ]] || fail "a broken shell.json is replaced"
rm "$shell_json" "$word_file" "$flag"

# The bar you see today is written down before the default changes
bar_migration() { SKEIN_PATH="$skein" bash "$skein/migrations/1798800000.sh"; }
bar_is() { jq -e "$1" "$shell_json" >/dev/null || fail "the migrated bar is $(jq -c . "$shell_json")"; }
bar_migration
bar_is '.clockStyle == "day" and .barLayout.center == ["clock", "weather"] and
  .barLayout.right == ["tray", "agents", "controlcenter", "bluetooth", "network", "audio", "display", "cpu", "battery", "update"]'
echo '{"controlCenter": true}' >"$shell_json"
bar_migration
bar_is '.barLayout.right == ["tray", "notifications", "controlcenter", "cpu", "battery", "update"] and (has("controlCenter") | not)'
echo '{"controlCenter": true, "notificationCenter": false}' >"$shell_json"
bar_migration
bar_is '.barLayout.right == ["tray", "controlcenter", "cpu", "battery", "update"] and (has("notificationCenter") | not)'
echo '{"textSize": 14, "clockStyle": "time", "barLayout": {"right": ["custom-vpn", "notifications", "audio"]}}' >"$shell_json"
bar_migration
bar_is '. == {"textSize": 14, "clockStyle": "time", "barLayout": {"left": [], "center": [], "right": ["custom-vpn", "audio"]}}'
echo '{"textSize": 14,' >"$shell_json"
bar_qml="$HOME/.config/quickshell/skein/Bar.qml"
echo '// old' >"$bar_qml"
bar_migration >/dev/null 2>&1 || fail "a broken shell.json stops the update"
[[ $(<"$shell_json") == '{"textSize": 14,' ]] || fail "the migration replaces a broken shell.json"
cmp "$package/config/quickshell/skein/Bar.qml" "$bar_qml" || fail "the migration leaves the old bar"
rm "$bar_qml".bak.*
echo '{"textSize": 14, "barLayout": {}, "clockStyle": "day", "controlCenter": true, "notificationCenter": true, "showCpu": true}' >"$shell_json"
"$skein/libexec/skein-menubar" reset
bar_is '. == {"textSize": 14}'
rm "$shell_json"

# An untouched menu.sh of the old menu says nothing; your own is reported, and neither is touched
extensions="$HOME/.config/skein/extensions/menu.sh"
menu_migration() { SKEIN_PATH="$skein" bash "$skein/migrations/1798850000.sh" 2>/dev/null; }
reports() { menu_migration | grep 'does not read' >/dev/null; }
rm -f "$extensions"
if reports; then fail "the migration reports a missing menu.sh"; fi
mkdir -p "${extensions%/*}"
cat >"$extensions" <<'SHIPPED'
# Overwrite parts of the skein-menu with user-specific submenus.
# See $SKEIN_PATH/libexec/skein-menu for functions that can be overwritten.
#
# WARNING: Overwritten functions will obviously not be updated when Skein changes.
#
# Example of minimal system menu:
#
# show_system_menu() {
#   case $(menu "System" "  Lock\n󰐥  Shutdown") in
#   *Lock*) skein_run skein-system-lock ;;
#   *Shutdown*) skein_run skein-system-shutdown ;;
#   *) back_to show_main_menu ;;
#   esac
# }
#
# Example of overriding just the about menu action: (Using zsh instead of bash (default))
#
# show_about() {
#   skein_exec skein-launch-or-focus-tui "zsh -c 'fastfetch; read -k 1'"
# }
SHIPPED
if reports; then fail "the migration reports the menu.sh that Skein shipped"; fi
echo '# mine' >>"$extensions"
cp "$extensions" "$HOME/menu.sh.before"
for _ in 1 2; do reports || fail "the migration does not report your menu.sh"; done
cmp "$HOME/menu.sh.before" "$extensions" || fail "the migration changes your menu.sh"
rm "$extensions" "$HOME/menu.sh.before"
rm -f "$bar_qml".bak.*

# A new computer's Kitty file, which a file of your own wins over, and which the font and size settings still change
kitty_conf="$HOME/.config/kitty/kitty.conf"
cmp "$package/config/kitty/kitty.conf" "$kitty_conf" || fail "the installed kitty.conf is not Skein's"
for line in 'font_family JetBrainsMono Nerd Font' 'font_size 11.0' 'window_margin_width 21.75' 'cursor_shape beam' 'shell_integration no-cursor'; do
  grep -qxF "$line" "$kitty_conf" || fail "kitty.conf lacks $line"
done
if grep -q opacity "$kitty_conf"; then fail "kitty.conf is see-through"; fi
[[ $(tail -n 1 "$kitty_conf") == "globinclude personal.conf" ]] || fail "kitty.conf does not load personal.conf last"
kitty_is() { # <size> <font> <margin>
  command -v kitty >/dev/null || return 0
  [[ $(kitty +runpy 'import sys; from kitty.config import load_config; o = load_config(sys.argv[-1]); print(o.font_size, o.font_family.family or o.font_family.system, o.window_margin_width.left)' "$kitty_conf" | tail -n 1) == "$1 $2 $3" ]]
}
kitty_is 11.0 'JetBrainsMono Nerd Font' 21.75 || fail "Kitty does not read the new values"
printf 'font_size 14\nfont_family Mine Mono\nwindow_margin_width 3\n' >"${kitty_conf%/*}/personal.conf"
kitty_is 14.0 'Mine Mono' 3.0 || fail "kitty's personal.conf does not win"
rm "${kitty_conf%/*}/personal.conf"
mkdir "$HOME/font-stubs"
printf '#!/bin/sh\necho "Other Mono"\n' >"$HOME/font-stubs/fc-list"
chmod +x "$HOME/font-stubs/fc-list"
PATH="$HOME/font-stubs:$PATH" "$skein/libexec/skein-font-set" "Other Mono" >/dev/null || fail "the font cannot be set"
[[ $("$skein/libexec/skein-font-current") == "Other Mono" ]] || fail "the font is not the one set"
"$skein/libexec/skein-display-text-size" 16 || fail "the text size cannot be set"
sed 's/^font_family .*/font_family Other Mono/; s/^font_size .*/font_size 14.5/' "$package/config/kitty/kitty.conf" |
  cmp - "$kitty_conf" || fail "the font or size setting changes more than its line"
"$skein/libexec/skein-display-text-size" reset || fail "the text size cannot be reset"
awk '$1 == "font_size" { size[FILENAME] = $2 + 0 } END { exit !(size[ARGV[1]] == size[ARGV[2]]) }' \
  "$package/config/kitty/kitty.conf" "$kitty_conf" || fail "reset does not give Kitty the size of a new computer"
grep -qx 'size = 10.5' "$HOME/.config/alacritty/alacritty.toml" || fail "reset does not give Alacritty its own size"

if grep -rIlF "$package" "$HOME"; then fail "these files name the package's own folder"; fi
if find "$HOME" -type l -lname "$package*" ! -path "$skein" | grep .; then fail "these links go to the package's own folder"; fi
if find "$HOME" ! -type l ! -perm -u+w | grep .; then fail "these copies are read-only"; fi
