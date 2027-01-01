#!/usr/bin/env bash

# The part of tests/check.sh for the desktop, with stand-ins: the network state without iw, where the
# names of the old menu lead, the bar restart while locked, the reminders, the accounts and cameras that are
# listed, and which files Settings may edit.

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

# Every name of the old menu leads to its new place. The stand-ins write down how they were called
menu="$work/skein"
stubs="$work/stubs"
mkdir -p "$menu/libexec" "$stubs" "$work/home"
ln -s "$root/lib" "$menu/lib"
cp "$root/libexec/skein-menu" "$root/libexec/skein-reminder" "$root/libexec/skein-restart-bar" "$menu/libexec/"
for cmd in skein-menu-share skein-transcode skein-launch-floating-terminal-with-presentation \
  skein-capture-screenrecording skein-notification-send; do
  cat >"$menu/libexec/$cmd" <<'STUB'
#!/usr/bin/env bash
echo "${0##*/} $*" >>"$HOME/ran"
[[ ${0##*/} != skein-capture-screenrecording || -n $RECORDING ]]
STUB
done
cat >"$menu/libexec/skein-launch-picker" <<'STUB'
#!/usr/bin/env bash
echo "${0##*/} $*" >>"$HOME/ran"
[[ " $* " == *" --dmenu "* ]] || exit 0
cat >/dev/null
[[ -n $CHOICE ]] && echo "$CHOICE"
STUB
cat >"$stubs/qs" <<'STUB'
#!/usr/bin/env bash
# Without --any-display a shell without WAYLAND_DISPLAY does not find the running one
[[ "$*" != *isLocked* ]] || { [[ "$*" == *--any-display* && $LOCKED != fails ]] && echo "$LOCKED"; exit; }
echo "qs ${*:5}" >>"$HOME/ran"
STUB
cat >"$stubs/xdg-terminal-exec" <<'STUB'
#!/usr/bin/env bash
echo "terminal ${*: -1}" | sed 's|/.*/||' >>"$HOME/ran"
STUB
# Reminders are the timers of a file, one a line
cat >"$stubs/systemctl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
*list-timers*) while read -r id; do echo "- - - - $id.timer $id.service"; done <"$HOME/timers" ;;
*NextElapseUSecMonotonic*) echo "1h 2min 3s" ;;
*) echo "systemctl $*" >>"$HOME/ran" ;;
esac
STUB
# Not every system has it
printf '#!/bin/sh\nshift\nexec "$@"\n' >"$stubs/timeout"
# Programs that skein-menu only looks for
printf '#!/bin/sh\n' | tee "$stubs/localsend" "$stubs/magick" >"$stubs/ffmpeg"
chmod +x "$menu/libexec"/* "$stubs"/*

# run <script> <argument>...
run() {
  rm -f "$work/home/ran"
  HOME="$work/home" XDG_CONFIG_HOME="$work/home" XDG_RUNTIME_DIR="$work/home" SKEIN_ROOT="$menu" SKEIN_PATH="$menu" \
    PATH="$stubs:$PATH" bash "$menu/libexec/$1" "${@:2}"
}
ran() { cat "$work/home/ran" 2>/dev/null; }

# leads <what runs> <name>...
leads() {
  local expected="$1" name
  for name in "${@:2}"; do
    run skein-menu "$name" >/dev/null 2>&1
    [[ "$(ran)" == "$expected" ]] || fail "skein-menu $name ran '$(ran)', not '$expected'"
  done
}
leads "qs bar panel menu" "" system main custom System nonsense
leads "skein-launch-picker --show drun -p Launch…" apps
leads "qs themes open" theme
leads "qs bar panel capture" capture trigger Capture
leads "qs bar panel reminder" reminder reminder-set
leads "qs settings page display" hardware
leads "qs settings page power" power
leads "qs settings page appearance" style font
leads "qs settings page advanced" setup
leads "qs settings page users" security
leads "qs settings page apps" install remove
leads "qs settings page system" update about learn
leads "qs settings open" settings
leads "skein-launch-floating-terminal-with-presentation $menu/libexec/skein-transcode" transcode
leads $'skein-capture-screenrecording --stop-recording\nqs bar panel capture' screenrecord
RECORDING=1 leads "skein-capture-screenrecording --stop-recording" screenrecord

asked="skein-launch-picker --dmenu --width 320 -p Share…"
leads "$asked" share
CHOICE="  Clipboard" leads "$asked"$'\n'"skein-menu-share clipboard" share
CHOICE="  File " leads "$asked"$'\n'"terminal skein-menu-share file" share
CHOICE="  Folder" leads "$asked"$'\n'"terminal skein-menu-share folder" share

# Without its program an action says so. The system may have it, so the lookup itself is replaced
command() { [[ $1 != -v || " $MISSING " != *" $2 "* ]] && builtin command "$@"; }
export -f command
MISSING="localsend localsend_app" leads "skein-notification-send 󰀦 LocalSend is not installed" share
MISSING=ffmpeg leads "skein-notification-send 󰀦 ffmpeg is not installed" transcode
MISSING=magick leads "skein-notification-send 󰀦 magick is not installed" transcode
unset -f command

# A locked bar is never restarted
for LOCKED in true false fails; do
  export LOCKED
  run skein-restart-bar >/dev/null 2>&1 || fail "skein-restart-bar fails when isLocked is $LOCKED"
  expected="systemctl --user restart skein-bar.service"
  [[ $LOCKED == true ]] && expected=""
  [[ "$(ran)" == "$expected" ]] || fail "skein-restart-bar, isLocked $LOCKED, ran '$(ran)'"
done
unset LOCKED

# Reminders as JSON, and cancelling one of them
first=skein-reminder-5m-1000
second=skein-reminder-10m-2000
printf '%s\n' "$first" "$second" >"$work/home/timers"
mkdir -p "$work/home/skein-reminders"
message=$'say "hi"\nthen go'
printf '%s' "$message" >"$work/home/skein-reminders/$first.message"
printf other >"$work/home/skein-reminders/$second.message"
json="$(SECONDS_SINCE_BOOT=0 run skein-reminder json)"
jq -e --arg message "$message" --arg first "$first" --arg second "$second" '
  length == 2 and ([.[].id] | sort) == ([$first, $second] | sort) and all(.[]; .at | type == "number") and
  (.[] | select(.id == $first) | .message) == $message' <<<"$json" >/dev/null || fail "skein-reminder json: $json"
run skein-reminder cancel "$first" >/dev/null 2>&1 || fail "skein-reminder cannot cancel"
[[ $(ran) == *"stop "*"$first"* && $(ran) != *"$second"* ]] || fail "cancelling one reminder ran '$(ran)'"
[[ -f $work/home/skein-reminders/$second.message ]] || fail "cancelling one reminder removes another's message"
for id in skein-bar "skein-reminder-1m-1.timer foo"; do
  run skein-reminder cancel "$id" >/dev/null 2>&1
  [[ $(ran) != *stop* ]] || fail "skein-reminder cancel $id ran '$(ran)'"
done

# The accounts of people: none that cannot log in, such as the Nix build users
cat >"$stubs/getent" <<'STUB'
#!/bin/sh
case $1 in
group) echo 'wheel:x:10:ana' ;;
passwd) printf '%s\n' 'ana:x:1000:100:Ana:/home/ana:/run/current-system/sw/bin/bash' \
  'nixbld1:x:30001:30000:Nix build user 1:/var/empty:/run/current-system/sw/bin/nologin' \
  'svc:x:1001:100::/var/empty:/bin/false' ;;
esac
STUB
cat >"$stubs/v4l2-ctl" <<'STUB'
#!/bin/sh
printf '%s\n' 'Front Camera (usb-1):' '	/dev/video0' '	/dev/video1' '	/dev/media0' '' \
  'Desk Camera: 4K (usb-2):' '	/dev/video2' '	/dev/video3' '	/dev/media1'
STUB
chmod +x "$stubs/getent" "$stubs/v4l2-ctl"
users="$(PATH="$stubs:$PATH" bash "$root/libexec/skein-users-list")"
jq -e 'map(.name) == ["ana"] and .[0].admin' <<<"$users" >/dev/null || fail "skein-users-list: $users"

cameras="$(PATH="$stubs:$PATH" bash "$root/libexec/skein-capture-screenrecording" --list-webcams)"
[[ $cameras == $'/dev/video0\tFront Camera (usb-1)\n/dev/video2\tDesk Camera: 4K (usb-2)' ]] ||
  fail "skein-capture-screenrecording --list-webcams: $cameras"

# Only stand-ins and these programs, so that nothing real is looked for, stopped or recorded
rec="$work/rec"
mkdir -p "$rec"
for cmd in bash jq date mkdir sleep cat dirname; do ln -s "$(command -v "$cmd")" "$rec/$cmd"; done
for cmd in pkill slurp hyprpicker notify-send; do printf '#!/bin/sh\n' >"$rec/$cmd"; done
printf '#!/bin/sh\necho "$2" >"$HOME/pattern"\n[ -n "$RECORDING" ]\n' >"$rec/pgrep"
printf '#!/bin/sh\necho "[]"\n' >"$rec/hyprctl"
printf '#!/bin/sh\necho flatpak >>"$HOME/ran"\n' >"$rec/flatpak"
printf '#!/bin/sh\necho native >>"$HOME/ran"\n' >"$rec/gpu-screen-recorder"
chmod +x "$rec"/*

# record <argument>...
record() {
  rm -f "$work/home/ran"
  env -i HOME="$work/home" PATH="$rec" RECORDING="$RECORDING" SKEIN_SCREENRECORD_DIR="$work/videos" \
    SKEIN_SCREENRECORD_USE_PORTAL=true bash "$root/libexec/skein-capture-screenrecording" "$@"
}

for argument in --active --list-webcams --stop-recording; do record "$argument" >/dev/null 2>&1; done
[[ ! -d $work/videos ]] || fail "--active, --list-webcams or --stop-recording made the recordings folder"
output="$(RECORDING=1 record --active 2>&1)" || fail "--active fails while recording"
[[ -z $output ]] || fail "--active printed: $output"
record --active && fail "--active succeeds without a recording"

record >/dev/null 2>&1
[[ -d $work/videos ]] || fail "the recordings folder was not created"
[[ $(ran) == native ]] || fail "with gpu-screen-recorder installed, '$(ran)' recorded"
rm "$rec/gpu-screen-recorder"
record >/dev/null 2>&1
[[ $(ran) == flatpak ]] || fail "without gpu-screen-recorder, '$(ran)' recorded"

pattern="$(cat "$work/home/pattern")"
for line in "gpu-screen-recorder -w eDP-1" "/run/current-system/sw/bin/gpu-screen-recorder -w eDP-1"; do
  grep -qE -- "$pattern" <<<"$line" || fail "the recorder is not found as: $line"
done
for line in "bwrap --args 40 gpu-screen-recorder -w eDP-1" "/usr/bin/bwrap -- gpu-screen-recorder" \
  "flatpak run --command=gpu-screen-recorder com.dec05eba.gpu_screen_recorder" \
  "bash /x/skein-capture-screenrecording" "gsr-kms-server /tmp/socket"; do
  ! grep -qE -- "$pattern" <<<"$line" || fail "taken for the recorder: $line"
done

# Settings offers to edit only what can be written. Root can write anything
if ((EUID)); then
  home="$work/state"
  mkdir -p "$home/.config/hypr"
  touch "$home/.config/hypr/bindings.lua" "$home/.config/hypr/hypridle.conf"
  chmod a-w "$home/.config/hypr/hypridle.conf"
  state="$(env -i HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/state" XDG_DATA_HOME="$home/data" \
    XDG_CACHE_HOME="$home/cache" XDG_RUNTIME_DIR="$home" PATH="$stubs:$PATH" bash "$root/libexec/skein-settings-state")"
  jq -e '.editable | index("bindings") != null and index("hypridle") == null' <<<"$state" >/dev/null ||
    fail "skein-settings-state editable: $state"
fi

exit "$failed"
