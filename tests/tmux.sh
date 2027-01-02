#!/usr/bin/env bash

# The pane keys of a tmux.conf, by default Skein's, in a real tmux: tests/tmux.sh [<tmux.conf>]
# A second tmux is the terminal: send-keys alone does not go through the key bindings.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
conf="${1:-$root/config/tmux/tmux.conf}"
command -v tmux >/dev/null || { echo "tmux is not installed" >&2; exit 1; }

dir="$(mktemp -d)"
export HOME="$dir" TMUX_TMPDIR="$dir" SHELL=/bin/sh
unset TMUX
inner() { tmux -L "in$$" "$@"; }
outer() { tmux -L "out$$" "$@"; }
trap 'outer kill-server 2>/dev/null; inner kill-server 2>/dev/null; rm -rf "$dir"' EXIT

failed=0
until_true() { # <what> <command>...
  local what=$1 _
  shift
  for _ in {1..60}; do
    "$@" && return
    sleep 0.05
  done
  echo "tmux keys: $what" >&2
  failed=1
  return 1
}
press() { outer send-keys -t terminal "$@"; }
active() { [[ $(inner display -p -t test '#{pane_id}') == "$1" ]]; }
shows() { [[ $(inner capture-pane -p -t "$1") == *"$2"* ]]; }
hides() { ! shows "$@"; }
runs() { [[ $(inner display -p -t "$1" '#{pane_current_command}') == "$2" ]]; }
received() { [[ $(tr '\n' ' ' <"$dir/got") == "$1" ]]; }
shell="env PS1='$ ' /bin/sh"
window() { # a new window with one shell, in $first
  first="$(inner new-window -P -F '#{pane_id}' -t test "$shell")"
  until_true "no prompt" shows "$first" '$'
}
split() { # <-h or -v>: a second shell, in $second
  second="$(inner split-window "$1" -P -F '#{pane_id}' -t "$first" "$shell")"
  until_true "no prompt" shows "$second" '$'
}
goes() { # <key> <pane>
  press "$1"
  until_true "$1 does not move the focus" active "$2"
}
# What is typed after the key shows where the focus stayed
stays() { # <key> <pane> <marker>
  press "$1"
  press -l "$3"
  until_true "$1 wraps or reaches the shell" shows "$2" "\$ $3" && active "$2" || failed=1
  press C-u
}

inner -f "$conf" new-session -d -s test -x 100 -y 30 "$shell" || exit 1
outer -f /dev/null new-session -d -s terminal -x 100 -y 30 "tmux -L in$$ attach -t test" || exit 1
inner source-file "$conf" || { echo "tmux keys: tmux cannot load $conf" >&2; failed=1; }
until_true "no client attached" eval '[[ -n $(inner list-clients) ]]' || exit 1

# Your own file wins over Skein's
if (($# == 0)); then
  mkdir -p "$HOME/.config/tmux"
  echo 'set -g history-limit 1234' >"$HOME/.config/tmux/personal.conf"
  inner source-file "$conf"
  [[ $(inner show -gv history-limit) == 1234 ]] || { echo "tmux keys: personal.conf does not win" >&2; failed=1; }
  rm "$HOME/.config/tmux/personal.conf"
fi

window
split -h
goes C-h "$first"
stays C-h "$first" left
stays C-k "$first" top
stays C-j "$first" bottom
goes C-l "$second"
stays C-l "$second" right

window
split -v
goes C-k "$first"
stays C-k "$first" top
goes C-j "$second"
stays C-j "$second" bottom

# One pane: nothing is run, erased or moved
window
press -l 'touch ran'
press Left Left Left C-k C-h C-j C-l
press -l X
until_true "a pane key changed the command line" shows "$first" '$ touch Xran'
[[ ! -e $dir/ran && ! -e $dir/Xran ]] || { echo "tmux keys: a pane key ran the command" >&2; failed=1; }

window
press -l 'echo old-output'
press Enter
until_true "echo did not run" shows "$first" old-output
press C-Space C-l
until_true "prefix C-l does not clear the screen" hides "$first" old-output

# Prints the code of each byte it gets, under the name of the program it stands in for
printf '#include <stdio.h>\nint main(void) { int c; setvbuf(stdout, 0, _IONBF, 0); while ((c = getchar()) != EOF) printf("%%d\\n", c); }\n' >"$dir/stand-in.c"
cc -o "$dir/stand-in" "$dir/stand-in.c" || exit 1
for name in nvim .nvim-wrapped vim view fzf preview; do
  cp "$dir/stand-in" "$dir/$name"
  window
  split -h
  : >"$dir/got"
  inner respawn-pane -k -t "$first" "stty raw -echo; exec '$dir/$name' >'$dir/got'"
  inner select-pane -t "$first"
  until_true "$name does not start" runs "$first" "$name" || continue
  if [[ $name == preview ]]; then
    goes C-l "$second"
  else
    press C-h C-j C-k C-l
    until_true "$name does not get the keys" received "8 10 11 12 "
    active "$first" || { echo "tmux keys: a key moved the focus away from $name" >&2; failed=1; }
  fi
done

# Kitty does not speak tmux's extended keys: the bytes its own config sends for Alt+Shift+Enter, and Alt+Enter's
at() { inner display -p -t "$1" "#{pane_$2}"; }
splits() { # <send-keys argument>... : the pane the key makes, in $second
  window
  outer send-keys -t terminal "$@"
  until_true "no split for ${*: -1}" eval '[[ $(inner display -p -t test "#{window_panes}") == 2 ]]' || return 1
  second="$(inner display -p -t test '#{pane_id}')"
}
sequence="$(sed -n 's/^map alt+shift+enter send_text all //p' "$root/config/kitty/kitty.conf")"
if [[ -z $sequence ]]; then
  echo "tmux keys: kitty.conf sends nothing for Alt+Shift+Enter" >&2
  failed=1
elif splits -l "$(printf '%b' "$sequence")"; then
  [[ $(at "$second" top) == "$(at "$first" top)" && $(at "$second" left) -gt $(at "$first" left) ]] ||
    { echo "tmux keys: Alt+Shift+Enter from Kitty does not split beside" >&2; failed=1; }
fi
if splits M-Enter; then
  [[ $(at "$second" left) == "$(at "$first" left)" && $(at "$second" top) -gt $(at "$first" top) ]] ||
    { echo "tmux keys: Alt+Enter does not split downwards" >&2; failed=1; }
fi

exit "$failed"
