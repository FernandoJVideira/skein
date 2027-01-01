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
# Settings is the largest part, and each of its pages is only read when it is opened
for page in config/quickshell/skein/*Page.qml; do
  page="$(basename "$page" Page.qml)"
  [[ $page == Settings ]] && continue # what the pages are made of
  timeout 60 qs -c skein ipc call settings page "${page,}" || fail "the Settings page $page does not open"
  sleep 1
done
# Panels of items on the bar and off it; check.sh looks for errors in the shell's log
for panel in menu calendar controlcenter audio bluetooth capture reminder; do
  timeout 60 qs -c skein ipc call bar panel "$panel" || fail "the panel $panel cannot be asked for"
  sleep 1
done

# The wallpaper: no picture, a picture in each fit, a second one with a name a URL has to encode, and none again
background_is() {
  wait_for 20 bash -c '[[ $(qs -c skein ipc call background status) == "$0" ]]' "$1" || fail "the wallpaper is not $1"
}
libexec="$HOME/.local/share/skein/libexec"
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

kill -0 "$shell" 2>/dev/null || fail "the shell stopped by itself"
echo "  $(timeout 60 qs -c skein ipc show | grep -c '^target') parts answer"
