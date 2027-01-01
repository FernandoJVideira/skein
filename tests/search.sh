#!/usr/bin/env bash
# Order and history of the search, its file search and its sums, with stand-ins.
set -uo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failed=0

problem() {
  echo "  $*"
  failed=1
}

# Order, history and actions
qml=""
for path in qml qml-qt6 qml6 /usr/lib64/qt6/bin/qml /usr/lib/qt6/bin/qml; do
  qml="$(command -v "$path")" && break
done
if [[ -n $qml ]]; then
  HOME="$work" QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 60 "$qml" "$root/tests/search.qml" || problem "search.qml fails"
else
  problem "the qml program of Qt is not installed"
fi

# Programs the scripts need, without the fd and qalc of this computer
mkdir -p "$work/tools" "$work/bin" "$work/home" "$work/run"
for tool in bash env awk sort head cut mktemp rm timeout cat; do
  ln -s "$(command -v "$tool")" "$work/tools/$tool"
done
run() { # <path> <script> <text>
  env -i HOME="$work/home" XDG_RUNTIME_DIR="$work/run" PATH="$1" "$work/tools/bash" "$root/libexec/$2" "$3"
}

# File search
run "$work/tools" skein-search-files note
[[ $? == 127 ]] || problem "a missing fd does not give 127"
printf '%s\n' '#!/bin/sh' 'printf "%s\0" "$@" >"$HOME/fd-args"' \
  'printf "%s\0" "$HOME/a folder/longer note" "$HOME/a \"b\" '\''c'\''" "$HOME/line' 'break"' >"$work/bin/fd"
chmod +x "$work/bin/fd"
mapfile -d '' found < <(run "$work/bin:$work/tools" skein-search-files '-x; note')
wanted=("$work/home/a \"b\" 'c'" "$work/home/line
break" "$work/home/a folder/longer note")
[[ ${#found[@]} == 3 && ${found[*]} == "${wanted[*]}" ]] || problem "names with spaces, quotes or line breaks: ${found[*]}"
mapfile -d '' args <"$work/home/fd-args"
[[ " ${args[*]} " == *" --fixed-strings "* && " ${args[*]} " == *" --one-file-system "* &&
  " ${args[*]} " == *" -- -x; note $work/home "* && " ${args[*]} " != *" --hidden "* ]] ||
  problem "fd is called with: ${args[*]}"
if real_fd="$(command -v fd)"; then
  ln -sf "$real_fd" "$work/bin/fd"
  mkdir -p "$work/home/my notes" "$work/home/node_modules" "$work/home/.hidden"
  touch "$work/home/my notes/note one" "$work/home/node_modules/note" "$work/home/.hidden/note"
  mapfile -d '' found < <(run "$work/bin:$work/tools" skein-search-files note)
  [[ ${#found[@]} == 2 && ${found[0]} == "$work/home/my notes/" && ${found[1]} == "$work/home/my notes/note one" ]] ||
    problem "fd finds: ${found[*]}"
else
  echo "  skipped: file search with a real fd"
fi

# Sums: what is refused never reaches qalc
printf '%s\n' '#!/bin/sh' 'echo "$*" >>"'"$work"'/qalc-args"' 'echo 42' >"$work/bin/qalc"
chmod +x "$work/bin/qalc"
"$work/bin/qalc" >/dev/null # macOS is slow to start a new program the first time, longer than the time limit
rm "$work/qalc-args"
for text in 'command(1)' 'command("id")' 'load(/etc/passwd)' 'plot(x)' '1;ls' '$(id)+1' '`id`+1' '1|2+1' '1>x+1' \
  "1+'1'" '--help+1' '2048' '12 in' '5 usd to eur' $'1+1\nload(1)' "$(printf '1+%.0s' {1..100})1"; do
  [[ -z $(run "$work/bin:$work/tools" skein-calculate "$text") ]] || problem "a result for: $text"
done
[[ ! -e $work/qalc-args ]] || problem "refused text reaches qalc: $(<"$work/qalc-args")"
[[ $(run "$work/bin:$work/tools" skein-calculate '12*7') == 42 ]] || problem "a sum gives no result"
[[ $(<"$work/qalc-args") == *"-nocurrencies"*"upxrates 0"* || $(<"$work/qalc-args") == *"upxrates 0"*"-nocurrencies"* ]] ||
  problem "qalc may fetch exchange rates: $(<"$work/qalc-args")"
[[ $(<"$work/qalc-args") == *"-- 12*7" ]] || problem "text could be read as an option"
if real_qalc="$(command -v qalc)"; then
  ln -sf "$real_qalc" "$work/bin/qalc"
  expect() { # <text> <result>
    local got
    got="$(run "$work/bin:$work/tools" skein-calculate "$1")"
    [[ $got == "$2" ]] || problem "$1 gives '$got', not '$2'"
  }
  expect '12*7' 84
  expect 'sqrt(16)+2^3' 12
  expect '2 in to cm' '5.08 cm'
  expect '20 C to F' '68 °F'
  expect '5-20' '-15'
  expect '5 ft + 3 in to cm' '160.02 cm'
  expect '1/0' ''
else
  echo "  skipped: sums with a real qalc"
fi

exit "$failed"
