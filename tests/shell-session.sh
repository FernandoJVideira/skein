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

qs -c skein -n >"$work/qs.log" 2>&1 &
shell=$!

wait_for 30 qs -c skein ipc call picker isOpen || fail "the shell does not answer"
# Settings is the largest part, and each of its pages is only read when it is opened
for page in config/quickshell/skein/*Page.qml; do
  page="$(basename "$page" Page.qml)"
  [[ $page == Settings ]] && continue # what the pages are made of
  timeout 60 qs -c skein ipc call settings page "${page,}" || fail "the Settings page $page does not open"
  sleep 1
done

# The agents page and panel are open to everyone, but only ask for usage with AI on
ai="$HOME/.local/share/skein/libexec/skein-ai"
open_agents() { timeout 60 qs -c skein ipc call settings page agents; timeout 60 qs -c skein ipc call bar panel agents; }
[[ ! -e $HOME/asked ]] || fail "the shell asks for agent usage with AI off"
for _ in 1 2; do
  "$ai" on
  wait_for 20 test -e "$HOME/asked" || fail "the shell does not notice that AI is turned on"
  "$ai" off
  sleep 2
  rm "$HOME/asked"
  open_agents
  sleep 18 # longer than the page waits before it asks again
  [[ ! -e $HOME/asked ]] || fail "the shell keeps asking for agent usage after AI is turned off"
done

kill -0 "$shell" 2>/dev/null || fail "the shell stopped by itself"
echo "  $(timeout 60 qs -c skein ipc show | grep -c '^target') parts answer"
