#!/bin/bash

# Checks for Skein. They run on every push (.github/workflows/check.yml) and by hand:
#
#   tests/check.sh                  all of them
#   tests/check.sh scripts qml      only these
#
#   scripts   the shell scripts parse, and ShellCheck has no warnings
#   data      the Lua, Python, JSON and TOML files parse
#   qml       the QML files parse, and qmllint has no warnings of the kinds it can judge
#   distro    every adapter in distro/ has what the rest of Skein uses, and nothing outside it names
#             a package manager
#   packages  the packages Skein installs exist, together, on the distribution this runs on. Asks its
#             repositories, and needs those the installer adds (distro/*/install/repositories.sh)
#   shell     Skein's shell starts on a virtual screen, answers, opens every page of Settings, and
#             logs no errors in its code
#
# This file is the same for every distribution; the packages it needs are in the workflow. That
# runs packages and shell on each distribution, and the others on Fedora only: their answer depends
# on the version of the tools, not on the distribution, and Arch's change without notice.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root" || exit 1
git ls-files >/dev/null || exit 1 # says why, instead of finding nothing to check

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failed=()

problem() { echo "  $*" >&2; bad=1; }

need() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null || { problem "$cmd is not installed"; return 1; }
  done
}

# Qt's tools have another name or folder on each distribution
qt_tool() {
  local path
  for path in "$1" "$1-qt6" "$1"6 /usr/lib64/qt6/bin/"$1" /usr/lib/qt6/bin/"$1"; do
    command -v "$path" && return
  done
  return 1
}

# Regular files Git knows, or is about to: not the links in bin/
files() {
  git ls-files --cached --others --exclude-standard -- "$@" | while IFS= read -r file; do
    [[ -f $file && ! -L $file ]] && printf '%s\n' "$file"
  done
}

# Files whose first line names one of the given interpreters
run_by() {
  local file line
  files | while IFS= read -r file; do
    IFS= read -r line 2>/dev/null <"$file"
    [[ $line =~ ^'#!'.*[/\ ]($1)([0-9. ]|$) ]] && printf '%s\n' "$file"
  done
}

check_scripts() {
  need shellcheck || return
  local file scripts
  mapfile -t scripts < <({ files '*.sh'; run_by 'bash|sh'; } | sort -u)
  ((${#scripts[@]})) || { problem "found no scripts"; return; }
  for file in "${scripts[@]}"; do
    bash -n "$file" || bad=1
  done
  # The files in install/ and lib/ are sourced and have no first line to tell the shell by
  shellcheck --shell=bash --severity=warning --format=gcc "${scripts[@]}" || bad=1
  echo "  ${#scripts[@]} scripts"
}

check_data() {
  need luac python3 jq || return
  local file count=0
  while IFS= read -r file; do
    luac -p "$file" || bad=1
    ((count++))
  done < <(files '*.lua')
  while IFS= read -r file; do
    python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$file" || bad=1
    ((count++))
  done < <({ files '*.py'; run_by python; } | sort -u)
  while IFS= read -r file; do
    jq empty "$file" || problem "$file"
    ((count++))
  done < <(files '*.json')
  while IFS= read -r file; do
    python3 -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' "$file" || problem "$file"
    ((count++))
  done < <(files '*.toml')
  ((count)) || problem "found no data files"
  echo "  $count files"
}

check_qml() {
  local lint file
  lint="$(qt_tool qmllint)" || { problem "qmllint is not installed"; return; }

  # Switched off: everything that depends on how well qmllint knows Quickshell's types. It gets
  # many of them wrong, and others with each version. The shell check covers wrong types and imports.
  local category off=()
  for category in import unqualified missing-property missing-type unresolved-type incompatible-type \
    uncreatable-type property-override signal-handler-parameters Quick.anchor-combinations \
    confusing-expression-statement unused-imports; do
    off+=("--$category" disable)
  done
  while IFS= read -r file; do
    "$lint" -W 0 "${off[@]}" "$file" || problem "$file"
  done < <(files '*.qml')
}

# Runs a command with the adapter of the given system (an ID of os-release) loaded
with_adapter() (
  echo "ID=$1" >"$work/os-release"
  case "$1" in
  nobara) echo "ID_LIKE=fedora" ;;
  cachyos) echo "ID_LIKE=arch" ;;
  esac >>"$work/os-release"
  SKEIN_OS_RELEASE="$work/os-release"
  # shellcheck source=lib/distro.sh
  source lib/distro.sh || exit 1
  shift
  "$@"
)

adapter_is_complete() {
  local name missing=0
  for name in "$@"; do
    declare -F "$name" >/dev/null || declare -p "$name" &>/dev/null ||
      { echo "  $DISTRO_ID: $name is missing" >&2; missing=1; }
  done
  for name in guard repositories packages services login clean-up; do
    [[ -f $DISTRO_DIR/install/$name.sh ]] ||
      { echo "  $DISTRO_ID: install/$name.sh is missing" >&2; missing=1; }
  done
  return "$missing"
}

check_distro() {
  local id name names pattern
  pattern='\bDISTRO_[A-Z0-9_]+|\bdistro_[a-z0-9_]+'
  # The names an adapter has to have are the first column of the table in distro/README.md
  mapfile -t names < <(grep '^|' distro/README.md | cut -d'|' -f2 | grep -oP "$pattern" | sort -u)
  ((${#names[@]})) || { problem "found no names in distro/README.md"; return; }
  for id in fedora arch cachyos; do
    with_adapter "$id" adapter_is_complete "${names[@]}" || bad=1
  done
  with_adapter nobara true 2>/dev/null && problem "Nobara is not refused"

  while IFS= read -r name; do
    [[ " ${names[*]} DISTRO_ID DISTRO_DIR distro_list " == *" $name "* ]] ||
      problem "$name is used, but is not in distro/README.md"
  done < <(git grep -hoIP "$pattern" -- bin config default install install.sh lib libexec ':!lib/distro.sh' | sort -u)

  # Migrations are history, boot.sh runs before there is an adapter, and comments may say anything
  if git grep -nIP '^(?!\s*(#|//)).*(?<![\w.-])(dnf5?|rpm|pacman|yay|paru|authselect)\s+-?[a-z]' \
    -- bin config default install install.sh lib libexec ':!*.md'; then
    problem "a package manager is named outside distro/"
  fi
}

adapter_packages() {
  distro_list base.packages
  printf '%s\n' "$DISTRO_VIM_PACKAGE" "${DISTRO_FIDO2_PACKAGES[@]}" "${DISTRO_FINGERPRINT_PACKAGES[@]}"
}

check_packages() {
  local id output packages aur
  id="$(. /etc/os-release && echo "$ID")"
  mapfile -t packages < <(with_adapter "$id" adapter_packages)
  ((${#packages[@]})) || { problem "found no packages"; return; }

  case "$id" in
  fedora)
    mapfile -t -O "${#packages[@]}" packages < <(with_adapter "$id" distro_list copr.packages)
    mapfile -t -O "${#packages[@]}" packages < <(with_adapter "$id" distro_list base.groups | sed 's/^/@/')
    # Works out the whole installation, then answers no
    output="$(LC_ALL=C dnf install --assumeno "${packages[@]}" 2>&1)"
    grep -q '^Transaction Summary' <<<"$output" || { grep -v 'is already installed' <<<"$output" | head -n 20; bad=1; }
    ;;
  arch | cachyos)
    need curl jq || return
    output="$(LC_ALL=C pacman -Sp --noconfirm --print-format %n "${packages[@]}" 2>&1)" ||
      { grep '^error' <<<"$output"; bad=1; }
    mapfile -t aur < <(with_adapter "$id" distro_list aur.packages)
    output="$(curl -fsSG https://aur.archlinux.org/rpc/v5/info "${aur[@]/#/-darg[]=}" | jq -r '.results[].Name')"
    for id in "${aur[@]}"; do
      grep -qxF "$id" <<<"$output" || problem "$id is not in the AUR"
    done
    packages+=("${aur[@]}")
    ;;
  *) problem "there is no package check for $id" ;;
  esac
  echo "  ${#packages[@]} packages and groups"
}

check_shell() {
  need qs sway dbus-run-session || return
  local runtime="$work/run" home="$work/home" log="$work/qs.log"
  mkdir -p "$home/.local/share" "$home/.config/quickshell"
  mkdir -m 700 "$runtime"
  ln -s "$root" "$home/.local/share/skein"
  cp -r config/quickshell/skein "$home/.config/quickshell/skein"
  echo 'output HEADLESS-1 resolution 1920x1080' >"$work/sway.conf"

  # Nothing of the session this is started from: its screen, its settings, its programs
  env -i PATH="$PATH" HOME="$home" XDG_RUNTIME_DIR="$runtime" LANG=C.UTF-8 QT_QPA_PLATFORM=wayland \
    WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman LIBGL_ALWAYS_SOFTWARE=1 \
    dbus-run-session bash "$root/tests/shell-session.sh" "$work" || bad=1

  # A mistake inside a function does not stop the shell, it only logs it
  if grep -E 'ReferenceError|TypeError|SyntaxError|is not a type|Failed to load' "$log"; then
    problem "the shell logged errors in its code"
  fi
  ((bad)) && [[ -f $log ]] && { echo "  --- the shell's log"; tail -n 40 "$log"; }
}

checks=("$@")
((${#checks[@]})) || checks=(scripts data qml distro packages shell)
for check in "${checks[@]}"; do
  declare -F "check_$check" >/dev/null || { echo "No such check: $check" >&2; exit 2; }
done
for check in "${checks[@]}"; do
  echo "== $check"
  bad=0
  "check_$check"
  if ((bad)); then failed+=("$check"); echo "  FAILED"; else echo "  ok"; fi
done

((${#failed[@]} == 0)) || { echo "Failed: ${failed[*]}" >&2; exit 1; }
