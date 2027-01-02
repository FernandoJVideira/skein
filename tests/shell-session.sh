#!/usr/bin/env bash

# The part of tests/check.sh that runs inside its own D-Bus session: starts Skein's shell on a
# virtual screen and talks to it. Sway stands in for Hyprland, which needs a graphics card.

work="$1"
trap 'kill $(jobs -p) 2>/dev/null; wait' EXIT

fail() { echo "  $*" >&2; exit 1; }

# <seconds> <command>: waits until the command succeeds
wait_for() {
  local tries=$(($1 * 5))
  shift
  until timeout 10 "$@" >/dev/null 2>&1; do
    ((tries-- > 0)) || return 1
    sleep 0.2
  done
}

sway -c "$work/sway.conf" >"$work/sway.log" 2>&1 &
wait_for 20 bash -c 'compgen -G "$XDG_RUNTIME_DIR/wayland-?"' || { cat "$work/sway.log"; fail "the virtual screen did not start"; }
WAYLAND_DISPLAY="$(basename "$(compgen -G "$XDG_RUNTIME_DIR/wayland-?" | head -n 1)")"
export WAYLAND_DISPLAY

# The default bar has no agents item, and the AI test below needs one
"$HOME/.local/share/skein/libexec/skein-menubar" set barLayout '{"right": ["agents"]}' || fail "the bar cannot be set"

qs -c skein -n >"$work/qs.log" 2>&1 &
shell=$!

wait_for 30 qs -c skein ipc call picker isOpen || fail "the shell does not answer"
# skein-restart-bar asks like this, so the option must exist in this Quickshell
[[ $(timeout 60 qs -c skein ipc --any-display call lock isLocked) == false ]] || fail "the shell does not say whether it is locked"
# The keyboard walk needs something that can press keys; GitHub's checks must have it
keys=$(command -v wtype)
[[ $keys || -z ${CI:-} ]] || fail "wtype is missing, so the keyboard walk cannot run"
# The first key of a new virtual keyboard is lost: one stays for the whole session, and each call waits
press() { wtype -s 120 "$@"; }
picker_open() { timeout 60 qs -c skein ipc call picker isOpen; }
if [[ $keys ]]; then
  wtype -s 600000 &
  # Escape closing the search window shows that keys arrive
  timeout 60 qs -c skein ipc call picker open drun Search 640 480 false 0 "" "" "" || fail "the search window does not open"
  sleep 2
  [[ $(picker_open) == true ]] || fail "the search window is not open"
  press -k Escape
  sleep 1
  [[ $(picker_open) == false ]] || fail "the keys pressed here do not arrive"
fi
tabs=()
for _ in {1..30}; do tabs+=(-k Tab); done
# Settings is the largest part, and each of its pages is only read when it is opened
for page in config/quickshell/skein/*Page.qml; do
  page="$(basename "$page" Page.qml)"
  [[ $page == Settings ]] && continue # what the pages are made of
  timeout 60 qs -c skein ipc call settings page "${page,}" || fail "the Settings page $page does not open"
  sleep 1
  # Walks the page's controls
  [[ -z $keys ]] || press "${tabs[@]}"
done
# The Dock page with the Dock off and on, then at a row folded away under More
libexec="$HOME/.local/share/skein/libexec"
for on in false true; do
  "$libexec/skein-dock" set enabled "$on" || fail "the Dock cannot be set"
  sleep 1
  timeout 60 qs -c skein ipc call settings page appearance
  timeout 60 qs -c skein ipc call settings page dock || fail "the Dock page does not open"
  sleep 1
  [[ -z $keys ]] || press "${tabs[@]}"
done
timeout 60 qs -c skein ipc call settings page appearance
timeout 60 qs -c skein ipc call settings row dock "" Trash || fail "a row under More cannot be asked for"
sleep 3
if [[ $keys ]]; then
  # The row has the keyboard only if More unfolded; the file is the throwaway home's
  press -k space
  wait_for 10 jq -e '.showTrash == false' "$HOME/.config/skein/dock.json" || fail "the row under More is not reached"
fi
"$libexec/skein-dock" set enabled false
# One row, a row that is not there, and a page that is not there
for row in "dock::Show dock" "display::No such row" "nosuchpage::No such row"; do
  IFS=: read -r page section label <<<"$row"
  timeout 60 qs -c skein ipc call settings row "$page" "$section" "$label" || fail "the Settings row $row cannot be asked for"
  sleep 3 # longer than it waits for the row
done
# Search, clear it, walk the pages, then open a dropdown and close it. Space goes to a dropdown only:
# on other controls it would change the system
if [[ $keys ]]; then
  timeout 60 qs -c skein ipc call settings page display
  sleep 1
  press night
  press -k Escape
  press -k Down
  timeout 60 qs -c skein ipc call settings row appearance Wallpaper Fill
  sleep 2
  press -k space -k Down -k Escape
  press -k Escape
fi
# Panels of items on the bar and off it; check.sh looks for errors in the shell's log
for panel in menu calendar controlcenter audio bluetooth capture reminder; do
  timeout 60 qs -c skein ipc call bar panel "$panel" || fail "the panel $panel cannot be asked for"
  sleep 1
done

# The wallpaper: no picture, a picture in each fit, a second one with a name a URL has to encode, and none again
background_is() {
  wait_for 20 bash -c '[[ $(qs -c skein ipc call background status) == "$0" ]]' "$1" || fail "the wallpaper is not $1"
}
pictures="$HOME/.local/share/skein/themes/osaka-jade/backgrounds"
mkdir -p "$HOME/.config/skein/current"
background_is unloaded
"$libexec/skein-theme-bg-set" "$pictures/1-glowing-city.webp" >/dev/null || fail "the wallpaper cannot be set"
background_is cover
for fit in contain fill tile cover; do
  "$libexec/skein-wallpaper-fit" "$fit" || fail "the fit cannot be set to $fit"
  background_is "$fit"
done
cp "$pictures/2-shaded-entrance.webp" "$work/second #1 50%?.webp"
ln -nsf "$work/second #1 50%?.webp" "$HOME/.config/skein/current/background"
qs -c skein ipc call background refresh || fail "the wallpaper cannot be refreshed"
background_is cover
# The same path with other content is read again: junk does not show
echo junk >"$work/junk"
mv -f "$work/junk" "$work/second #1 50%?.webp"
qs -c skein ipc call background refresh || fail "the wallpaper cannot be refreshed"
sleep 1 # the status is also "unloaded" while the refresh runs
background_is unloaded
"$libexec/skein-theme-bg-set" "$pictures/1-glowing-city.webp" >/dev/null || fail "the wallpaper cannot be set"
background_is cover
# A theme without pictures
echo none >"$HOME/.config/skein/current/theme.name"
"$libexec/skein-theme-bg-next" >/dev/null || fail "the wallpaper cannot be cleared"
sleep 1 # the status is also "unloaded" while the refresh runs
background_is unloaded
rm "$HOME/.config/skein/current/theme.name"

# The agents page and panel are open to everyone, but only ask for agents and usage with AI on
ai="$HOME/.local/share/skein/libexec/skein-ai"
open_agents() { timeout 60 qs -c skein ipc call settings page agents; timeout 60 qs -c skein ipc call bar panel agents; }
[[ ! -e $HOME/asked ]] || fail "the shell asks for agent usage with AI off"
[[ ! -e $HOME/asked-core ]] || fail "the shell asks skein-core for agents with AI off"
for _ in 1 2; do
  "$ai" on
  wait_for 20 test -e "$HOME/asked" || fail "the shell does not notice that AI is turned on"
  open_agents
  wait_for 20 test -e "$HOME/asked-core" || fail "the agents page does not ask skein-core for the agents"
  "$ai" off
  sleep 2
  rm "$HOME/asked" "$HOME/asked-core"
  open_agents
  sleep 62 # longer than the page waits before it asks again
  [[ ! -e $HOME/asked ]] || fail "the shell keeps asking for agent usage after AI is turned off"
  [[ ! -e $HOME/asked-core ]] || fail "the shell asks skein-core for agents after AI is turned off"
done

# Panels open only on the screen Hyprland has focused, which sway does not have: a copy of the shell holds one
cp -r "$HOME/.config/quickshell/skein" "$work/motion"
cat >"$work/motion/shell.qml" <<'QML'
import Quickshell
import Quickshell.Io

ShellRoot {
  PanelWindow {
    id: bar

    anchors.top: true
    implicitHeight: 1
  }

  Panel {
    id: panel

    barWindow: bar
  }

  IpcHandler {
    target: "test"

    function toggle(): void {
      panel.toggle();
    }

    function shown(): bool {
      return panel.visible;
    }

    function speed(): int {
      return Skein.normal;
    }
  }
}
QML
qs -p "$work/motion" -n >"$work/motion.log" 2>&1 &
panels=$!
panel() { timeout 60 qs -p "$work/motion" ipc call test "$1"; }
panel_is() { [[ $(panel shown) == "$1" ]]; }
wait_for 30 qs -p "$work/motion" ipc call test shown || fail "the shell with a panel does not answer"
export -f panel panel_is
export work
# Sway does not list layer surfaces, so a dismissal is seen on the bus
gdbus monitor --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications >"$work/closed.log" 2>&1 &
monitor=$!
wait_for 10 grep -q 'is owned by' "$work/closed.log" || fail "the notifications cannot be watched"
# 2 is "dismissed"
closed() { grep -cF "NotificationClosed (uint32 $1, uint32 2)" "$work/closed.log"; }
shell_json="$HOME/.config/skein/shell.json"
for speed in slow:300 off:0; do
  jq --arg v "${speed%:*}" '.motion = $v' "$shell_json" >"$work/shell.json" && mv "$work/shell.json" "$shell_json"
  wait_for 20 bash -c '[[ $(panel speed) == "$0" ]]' "${speed#*:}" || fail "the shell does not take the speed ${speed%:*}"

  panel toggle
  panel_is true || fail "the panel does not open at ${speed%:*}"
  sleep 1
  panel toggle
  wait_for 5 bash -c 'panel_is false' || fail "the panel does not go at ${speed%:*}"
  panel toggle
  sleep 1
  panel toggle
  panel toggle # again while it closes
  sleep 1
  panel_is true || fail "the panel does not open again while it closes at ${speed%:*}"
  panel toggle
  wait_for 5 bash -c 'panel_is false' || fail "the reopened panel does not go at ${speed%:*}"

  id="$(gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify test 0 "" "Leaving" "" "[]" "{}" 60000)" || fail "no notification"
  id="${id#*uint32 }"
  id="${id%%,*}"
  sleep 1
  qs -c skein ipc call notifications dismiss || fail "the notification cannot be dismissed"
  [[ $speed != slow:* ]] || qs -c skein ipc call notifications dismiss || fail "a second dismissal fails"
  wait_for 5 grep -qF "NotificationClosed (uint32 $id, uint32 2)" "$work/closed.log" || fail "the dismissed notification stays at ${speed%:*}"
  sleep 1
  [[ $(closed "$id") == 1 ]] || fail "the notification is closed more than once at ${speed%:*}"
done
kill "$panels" "$monitor" 2>/dev/null
! grep -E 'ReferenceError|TypeError|SyntaxError|is not a type|Failed to load' "$work/motion.log" || fail "the panel logged errors"

kill -0 "$shell" 2>/dev/null || fail "the shell stopped by itself"
echo "  $(timeout 60 qs -c skein ipc show | grep -c '^target') parts answer"
