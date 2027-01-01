#!/usr/bin/env bash

# The part of tests/check.sh for the desktop, with stand-ins: the network state without iw, and the
# questions before the session ends.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failed=0
fail() { echo "  $*" >&2; failed=1; }

# Only these programs, so that iw is missing
bin="$work/bin"
mkdir -p "$bin" "$work/sys/wlan0/wireless" "$work/sys/wlan0/statistics"
for cmd in bash jq sed awk head cut tr sort paste grep cat; do ln -s "$(command -v "$cmd")" "$bin/$cmd"; done
printf '#!/bin/sh\necho "default via 10.0.0.1 dev wlan0"\n' >"$bin/ip"
cat >"$bin/nmcli" <<'STUB'
#!/bin/sh
[ -z "$FAIL_NMCLI" ] || exit 1
case "$*" in
"-t -f active,freq dev wifi list --rescan no") echo 'yes:2437 MHz' ;;
"-t -f active,freq,ssid dev wifi list --rescan no") printf '%s\n' 'no:5180 MHz:other' 'yes:2437 MHz:my\:net \\ 2' ;;
*GENERAL.CONNECTION*) echo home ;;
esac
STUB
chmod +x "$bin/ip" "$bin/nmcli"
echo 1 >"$work/sys/wlan0/statistics/rx_bytes"
echo 2 >"$work/sys/wlan0/statistics/tx_bytes"
echo 'wlan0: 0000 56. -54. -256' >"$work/wireless"

# network <script> <jq test> [<variable>=<value>]
network() {
  local output
  sed "s|/sys/class/net|$work/sys|g; s|/proc/net/wireless|$work/wireless|g" "$root/libexec/bar/$1" >"$work/$1"
  output="$(env "${@:3}" PATH="$bin" bash "$work/$1")" && jq -e "$2" <<<"$output" >/dev/null ||
    fail "$1 ${*:3}: $output"
}
network skein-network-info '.type == "wifi" and .connection == "home" and .band == "2.4 GHz"'
network skein-network-info '.type == "wifi" and .band == "" and .bandMode == "auto"' FAIL_NMCLI=1
network skein-bar-network '.essid == "my:net \\ 2" and .frequency == 2437 and .signal == 80'
network skein-bar-network '.type == "wifi" and .essid == "" and .frequency == 0' FAIL_NMCLI=1

# The system menu, with a picker that gives the answers of a file, one a line, and Escape after the last
menu="$work/skein"
mkdir -p "$menu/libexec" "$work/home"
ln -s "$root/lib" "$menu/lib"
cp "$root/libexec/skein-menu" "$root/libexec/skein-menu-index" "$menu/libexec/"
cat >"$menu/libexec/skein-launch-picker" <<'STUB'
#!/usr/bin/env bash
while (($#)); do
  case "$1" in -p) prompt=$2 ;; --search-extra) cp "$2" "$HOME/index" ;; esac
  shift
done
echo "$prompt $(sed '1!d; s/^[^ ]*  //')" >>"$HOME/asked"
answer="$(head -n1 "$HOME/answers")"
sed -i 1d "$HOME/answers"
[[ -n $answer ]] && printf '%s\n' "$answer"
STUB
for cmd in lock logout reboot shutdown; do
  printf '#!/bin/sh\necho %s >>"$HOME/ran"\n' "$cmd" >"$menu/libexec/skein-system-$cmd"
done
chmod +x "$menu/libexec"/*

# session <what ran> <answer>...
session() {
  local ran="$1"
  shift
  rm -f "$work/home/ran" "$work/home/asked"
  printf '%s\n' "$@" >"$work/home/answers"
  HOME="$work/home" XDG_CONFIG_HOME="$work/home" SKEIN_ROOT="$menu" SKEIN_PATH="$menu" \
    bash "$menu/libexec/skein-menu" $start >/dev/null 2>&1
  [[ "$(cat "$work/home/ran" 2>/dev/null)" == "$ran" ]] ||
    fail "skein-menu $start, answers '$*', ran '$(cat "$work/home/ran" 2>/dev/null)', not '$ran'"
}

start=system
session lock "  Lock"
for action in "logout|󰍃  Logout|󰍃  Log out|Log out now?" "reboot|󰜉  Reboot|󰜉  Restart|Restart now?" \
  "shutdown|󰐥  Shutdown|󰐥  Shut down|Shut down now?"; do
  IFS='|' read -r ran entry option question <<<"$action"
  session "" "$entry" "󰅖  Cancel"
  grep -qxF "$question Cancel" "$work/home/asked" || fail "$entry asks: $(cat "$work/home/asked")"
  session "" "$entry"
  session "$ran" "$entry" "$option"
done

# A search result is followed up to the question, which nothing answers for you
start=""
session "" ""
for label in Logout Reboot Shutdown; do
  result="$(grep "  $label"$'\t' "$work/home/index" | cut -f3)"
  [[ $result == "@replay:System|$label" ]] || fail "search does not list $label: $result"
  session "" "$result"
  [[ $(wc -l <"$work/home/asked") -eq 2 ]] || fail "following $label does not ask"
done
grep -qE "Cancel|Log out|Restart now|Shut down" "$work/home/index" && fail "search lists the answers of a question"
session reboot "@replay:System|Reboot" "󰜉  Restart"

exit "$failed"
