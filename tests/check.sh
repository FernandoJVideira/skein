#!/usr/bin/env bash

# Checks for Skein. They run on every push (.github/workflows/check.yml) and by hand:
#
#   tests/check.sh                  all of them
#   tests/check.sh scripts qml      only these
#
#   tokens    QML files take sizes, speeds, corners and colours from Skein.qml, and its text colours can be
#             read in every theme. "tokens <file>..." looks for numbers in those files only. Part of qml
#   scripts   the shell scripts parse, and ShellCheck has no warnings
#   data      the Lua, Python, JSON and TOML files parse, and units that ask for the desktop start after the session
#   qml       the QML files parse, qmllint has no warnings of the kinds it can judge, and every IconImage
#             is in a Loader
#   distro    every adapter in distro/ has what the rest of Skein uses, and nothing outside it names
#             a package manager
#   paths     nothing expects programs or data in fixed folders, which NixOS does not have
#   package   without Git, as a package installs it, Skein knows its version and leaves updating to the package
#   hypr      the window settings, pane keys, screens and Caps Lock choice of a new installation, with a
#             stand-in Hyprland, and tmux's pane keys
#             in a real tmux of its own
#   editor    the installer and a theme switch leave a Neovim setup of your own alone, every theme gives an NvChad
#             theme, Mason is asked only for what can be installed, the first start without a network says so in
#             one line, and the tmux key list shows the descriptions. Uses a real Neovim
#   state     themes, defaults and settings end up in your own folders, writable, when Skein itself is read-only
#   ai        turning AI off hides and stops all of it and keeps what is yours, turning it on brings it back,
#             an update leaves it on for those who used it, and no agent is started with an option that skips its questions
#   core      the Go code of Skein AI Core is formatted, vet has no complaints and its tests pass. The same for the
#             made-up project in tests/usage, whose own checks fail before the work is done
#   packages  the packages Skein installs exist, together, on the distribution this runs on. Asks its
#             repositories, and needs those the installer adds (distro/*/install/repositories.sh)
#   zsh       zsh starts without errors or downloads from a read-only copy, with its keys, options and aliases,
#             and choosing a shell keeps your ~/.zshrc
#   desktop   the network state is right without iw, old menu names lead to their new places, reminders work,
#             and the list of Settings' rows matches its pages
#   shell     Skein's shell starts on a virtual screen, answers, opens every page of Settings, and
#             logs no errors in its code. With AI off it never asks for agents or their usage. It runs from a copy
#             of Skein that nothing may change
#
# This file is the same for every distribution; the packages it needs are in the workflow. That
# runs packages and shell on each distribution, and the others on Fedora only: their answer depends
# on the version of the tools, not on the distribution, and Arch's change without notice.

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root" || exit 1
git ls-files >/dev/null || exit 1 # says why, instead of finding nothing to check

work="$(mktemp -d)"
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT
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

# A unit without this order is judged before the session has said which desktop it is, and skipped
session_units() {
  local unit
  for unit in config/systemd/user/*.{service,timer}; do
    grep -q '^ConditionEnvironment=XDG_CURRENT_DESKTOP=' "$unit" || continue
    grep -qE '^After=(.* )?graphical-session\.target( |$)' "$unit" ||
      problem "$unit asks for the desktop without After=graphical-session.target"
    [[ $unit != *.timer ]] || grep -qx 'DefaultDependencies=no' "$unit" ||
      problem "$unit loops with timers.target without DefaultDependencies=no"
  done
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
  session_units
  echo "  $count files"
}

# Sizes, speeds, corners and colours come from Skein.qml. The login screen repeats them: it is its own program
hand_written() { # [<file>...], all QML files by default
  local file list=()
  while IFS= read -r file; do
    [[ $file == */Skein.qml || $file == *default/greeter/shell.qml ]] || list+=("$file")
  done < <(if (($#)); then printf '%s\n' "$@"; else files '*.qml'; fi)
  ((${#list[@]})) || return 0
  awk '
    # What follows each "<key>:" of a line, up to the end of that binding
    function values(text, key, out,   n) {
      while (match(text, key "[ \t]*:")) {
        text = substr(text, RSTART + RLENGTH)
        out[++n] = text
        sub(/[;}].*/, "", out[n])
      }
      return n
    }
    function number(text) { return text ~ /(^|[^A-Za-z0-9_])\.?[0-9]/ }
    function report() { printf "%s:%d: %s\n", FILENAME, FNR, $0; found = 1 }
    {
      code = $0
      sub(/(^|[ \t])\/\/.*/, "", code)
      n = values(code, "(pointSize|pixelSize)", v)
      for (i = 1; i <= n; i++) {
        t = v[i]
        gsub(/Skein\.text[A-Za-z]*/, "token", t)
        sized = gsub(/[A-Za-z0-9_.]*([Hh]eight|[Ww]idth|[Ss]ize)\)? *\* *[0-9.]+/, "x", t)
        sized += gsub(/[0-9.]+ *\* *[A-Za-z0-9_.]*([Hh]eight|[Ww]idth|[Ss]ize)/, "x", t)
        if (number(t) || (code ~ /pointSize/ && !sized && v[i] !~ /Skein\.text(Small|Body|Title|Large|Display)/))
          report()
      }
      if (code !~ /property /) {
        n = values(code, "duration", v)
        for (i = 1; i <= n; i++) if (number(v[i])) report()
      }
      n = values(code, "([A-Za-z]*R|r)adius", v)
      for (i = 1; i <= n; i++) {
        t = v[i]
        gsub(/([Hh]eight|[Ww]idth) *\/ *2/, "x", t)
        gsub(/(^|[^A-Za-z0-9_.])0(\.0+)?/, " ", t)
        if (number(t)) report()
      }
      if (code ~ /["\047]#[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]+["\047]/) report()
      if (code ~ /Qt\.alpha\( *Skein\.foreground *,[^)]*[0-9]/) report()
    }
    END { exit found }
  ' "${list[@]}"
}

# The muted, alert and warning text of Skein.qml and the prompt's folder pill on each theme's background
theme_contrast() {
  awk '
    function hex(s,   i, n) {
      for (i = 1; i <= length(s); i++) n = n * 16 + index("0123456789abcdef", tolower(substr(s, i, 1))) - 1
      return n
    }
    function linear(v) { return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ^ 2.4 }
    # Luminance of colour "over" at strength a on colour "under", both rrggbb
    function lum(over, under, a,   i, c, l) {
      split("0.2126 0.7152 0.0722", weight, " ")
      for (i = 1; i <= 3; i++) {
        c = hex(substr(over, 2 * i - 1, 2)) * a + hex(substr(under, 2 * i - 1, 2)) * (1 - a)
        l += weight[i] * linear(c / 255)
      }
      return l
    }
    function contrast(over, under, a,   x, y) {
      x = lum(over, under, a)
      y = lum(under, under, 1)
      return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05)
    }
    function theme(   name, a, dark, c, i, role, seen, text) {
      name = file
      sub(/\/colors\.toml$/, "", name)
      if (fg == "" || bg == "") { print name ": no foreground or background"; bad = 1; return }
      if (name ~ /\/monochrome-[a-z]+$/) {
        split("red yellow green muted", role, " ")
        for (i = 1; i <= 4; i++) {
          c = own[role[i]]
          if (c == "" || contrast(c, bg, 1) < value["textContrast"]) {
            printf "%s: %s has contrast %.2f\n", name, role[i], contrast(c, bg, 1); bad = 1
          }
        }
      }
      # The pill of default/themed/starship.toml.tpl: 18% foreground on background, foreground text
      seen = contrast(fg, bg, 0.18)
      text = contrast(fg, bg, 1) / seen
      if (seen < 1.2 || text < 3) { printf "%s: the folder pill has contrast %.2f, its text %.2f\n", name, seen, text; bad = 1 }
      dark = lum(bg, bg, 1) < value["darkBelow"]
      for (a = value["mutedBase"]; a < 1 && contrast(fg, bg, a) < value["textContrast"]; a += value["mutedStep"]);
      if (a > 1) a = 1
      if (a > value["mutedBase"]) printf "  %s: muted at %.2f, contrast %.2f\n", name, a, contrast(fg, bg, a)
      if (contrast(fg, bg, a) < value["textContrast"] && a < 1) { print name ": muted is too faint"; bad = 1 }
      split("alert warning", role, " ")
      for (i = 1; i <= 2; i++) {
        c = dark ? onDark[role[i]] : onLight[role[i]]
        if (c == "" || contrast(c, bg, 1) < value["textContrast"]) {
          printf "%s: %s has contrast %.2f\n", name, role[i], contrast(c, bg, 1); bad = 1
        }
      }
    }
    FNR == 1 { if (file ~ /colors\.toml$/) theme(); file = FILENAME; fg = bg = ""; split("", own) }
    FILENAME ~ /Skein\.qml$/ && $2 == "property" {
      key = $4
      sub(/:$/, "", key)
      if ($3 == "real" && $5 ~ /^[0-9.]+$/) value[key] = $5
      if ($3 == "color" && split($0, part, "\"") == 5) {
        onDark[key] = substr(part[2], 2)
        onLight[key] = substr(part[4], 2)
      }
    }
    $1 == "foreground" || $1 == "background" {
      split($0, part, "\"")
      if ($1 == "foreground") fg = substr(part[2], 2); else bg = substr(part[2], 2)
    }
    $1 ~ /^(red|yellow|green|muted)$/ { split($0, part, "\""); own[$1] = substr(part[2], 2) }
    END {
      theme()
      if (!("darkBelow" in value && "textContrast" in value && "mutedBase" in value && "mutedStep" in value)) {
        print "Skein.qml: a contrast number is missing"; bad = 1
      }
      exit bad
    }
  ' config/quickshell/skein/Skein.qml themes/*/colors.toml
}

check_tokens() {
  hand_written "${token_files[@]}" || problem "write these with the tokens of Skein.qml"
  theme_contrast || problem "text cannot be read in every theme"
}

# Without a source, IconImage searches every icon folder, again on each colour or size change
icon_loaders() {
  local file line
  while IFS=: read -r file line _; do
    problem "$file:$line: load IconImage in a Loader, only when it has a source"
  done < <(files '*.qml' | tr '\n' '\0' | xargs -0 grep -Hn 'ControlsImpl\.IconImage {' |
    grep -v 'sourceComponent: ControlsImpl\.IconImage {')
}

check_qml() {
  local lint file
  check_tokens
  icon_loaders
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
  if [[ $DISTRO_ID == nixos ]]; then
    if distro_require_mutable 2>/dev/null; then echo "NixOS allowed the imperative installer" >&2; return 1; fi
    return "$missing"
  fi
  distro_require_mutable || return 1
  for name in guard repositories packages services login clean-up; do
    [[ -f $DISTRO_DIR/install/$name.sh ]] ||
      { echo "  $DISTRO_ID: install/$name.sh is missing" >&2; missing=1; }
  done
  return "$missing"
}

# The update check of NixOS, with a made-up flake.lock and a stand-in curl
nixos_updates() {
  local dir="$work/nixos-updates" output status
  mkdir -p "$dir/bin" "$dir/flake" "$dir/none"
  cat >"$dir/bin/curl" <<'STUB'
#!/usr/bin/env bash
new="$(printf 'b%.0s' {1..40})" old="$(printf 'a%.0s' {1..40})"
url=${!#}
options="-fsS --connect-timeout 10 --max-time 20 -H Accept: application/vnd.github.sha"
[[ -z ${FAIL_CURL:-} && "$*" == "$options $url" && $url == https://api.github.com/repos/o/* ]] || exit 22
repo=${url#https://api.github.com/repos/o/}
[[ -z ${FAIL_REPO:-} || $repo != "$FAIL_REPO"/* ]] || exit 22
[[ -z ${JUNK:-} ]] || repo=junk/commits/HEAD
case "$repo" in
moved/commits/HEAD | pinned/commits/HEAD | branch/commits/stable | tag/commits/v1 | slash/commits/release%2F1.0) echo "$new" ;;
same/commits/HEAD) echo "$old" ;;
junk/commits/HEAD) echo '{"message": "not a revision"}' ;;
*) exit 22 ;;
esac
STUB
  chmod +x "$dir/bin/curl"
  jq -n 'def input($repo; $extra):
      {locked: {rev: ("a" * 40)}, original: ({type: "github", owner: "o", repo: $repo} + $extra)};
    {root: "root", nodes: {
      root: {inputs: {moved: "moved", branch: "branch", tag: "tag", same: "same", pinned: "pinned",
        other: "other", follows: ["moved"], slash: "slash", junk: "junk"}},
      moved: input("moved"; {}), branch: input("branch"; {ref: "stable"}), tag: input("tag"; {ref: "v1"}),
      same: input("same"; {}), pinned: input("pinned"; {rev: "old"}), other: input("other"; {type: "git"}),
      slash: input("slash"; {ref: "release/1.0"}), junk: input("junk"; {})
    }}' >"$dir/flake/flake.lock"

  output="$(SKEIN_NIXOS_FLAKE="$dir/flake" PATH="$dir/bin:$PATH" with_adapter nixos distro_updates)" ||
    problem "NixOS cannot check for updates"
  [[ $output == $'moved\nbranch\ntag\nslash' ]] || problem "NixOS names the wrong inputs: $output"
  output="$(FAIL_REPO=moved SKEIN_NIXOS_FLAKE="$dir/flake" PATH="$dir/bin:$PATH" with_adapter nixos distro_updates)" ||
    problem "one input that cannot be reached breaks the check"
  [[ $output == $'branch\ntag\nslash' ]] || problem "with one input out of reach NixOS names: $output"
  FAIL_CURL=1 SKEIN_NIXOS_FLAKE="$dir/flake" PATH="$dir/bin:$PATH" with_adapter nixos distro_updates >/dev/null
  status=$?
  ((status == 1)) || problem "a failing network gives $status, not 1"
  output="$(JUNK=1 SKEIN_NIXOS_FLAKE="$dir/flake" PATH="$dir/bin:$PATH" with_adapter nixos distro_updates)"
  status=$?
  [[ $status == 1 && -z $output ]] || problem "answers that are no revision give $status: $output"
  SKEIN_NIXOS_FLAKE="$dir/none" with_adapter nixos distro_updates
  status=$?
  ((status == 2)) || problem "a NixOS without a flake gives $status, not 2"
  : >"$dir/none/flake.lock"
  SKEIN_NIXOS_FLAKE="$dir/none" with_adapter nixos distro_updates 2>/dev/null
  status=$?
  ((status == 1)) || problem "an empty flake.lock gives $status, not 1"
}

# The update of NixOS, with stand-ins for nix, sudo and nixos-rebuild
nixos_upgrade() {
  local dir="$work/nixos-upgrade" status output
  local home="$dir/home" bin="$dir/bin" flake="$dir/flake" fixture="$dir/skein"
  mkdir -p "$home/system" "$bin" "$flake" "$dir/run" "$fixture/libexec/systemd"
  cat >"$bin/nix" <<'STUB'
#!/usr/bin/env bash
while (($#)); do
  case "$1" in
  update) op=update ;;
  build) op=build ;;
  --flake) echo "$2" >"$HOME/ref" ;;
  --output-lock-file) echo "${NEW_LOCK:-new}" >"$2" ;;
  --out-link) [[ -z ${FAIL_BUILD:-} ]] || exit 1; ln -s "$HOME/system" "$2" ;;
  esac
  shift
done
STUB
  cat >"$bin/sudo" <<'STUB'
#!/usr/bin/env bash
[[ $1 == -* ]] && exit 0
[[ -z ${REFUSE_SUDO:-} ]] || exit 1
case "$1" in cp | nixos-rebuild | touch) ;; *) exit 1 ;; esac
[[ $1 == touch ]] || exec "$@"
STUB
  printf '#!/bin/sh\necho "$*" >"$HOME/switched"\n[ -z "$INTERRUPT" ] || { kill -INT "$PPID"; kill -INT $$; }\n[ -z "$FAIL_SWITCH" ]\n' >"$bin/nixos-rebuild"
  local cmd
  for cmd in git flock gum hyprctl tput; do printf '#!/bin/sh\nexit 0\n' >"$bin/$cmd"; done
  # BOOTED=1: the boot default is already the new system
  printf '#!/bin/sh\n[ -n "$BOOTED" ] && [ "$2" = /nix/var/nix/profiles/system ] && exec %q -f "$HOME/system"\nexec %q "$@"\n' \
    "$(command -v readlink)" "$(command -v readlink)" >"$bin/readlink"
  chmod +x "$bin"/*

  run() { # [<variable>=<value>...]
    echo old >"$flake/flake.lock"
    rm -f "$home/switched"
    output="$(env HOME="$home" PATH="$bin:$PATH" SKEIN_ROOT="$root" SKEIN_NIXOS_FLAKE="$flake" "$@" \
      bash "$root/libexec/skein-update-nixos" </dev/null 2>&1)"
    status=$?
  }
  expect() { # <what> <status> <flake.lock> <switched: yes or no>
    local switched=no
    [[ -e $home/switched ]] && switched=yes
    [[ $status == "$2" && $(<"$flake/flake.lock") == "$3" && $switched == "$4" ]] ||
      problem "skein-update-nixos, $1: status $status, $output"
  }
  run SKEIN_ASSUME_YES=1
  expect yes 0 new yes
  run SKEIN_ASSUME_YES=0
  expect no 130 old no
  run SKEIN_ASSUME_YES=1 NEW_LOCK=old
  expect "nothing newer" 0 old no
  run SKEIN_ASSUME_YES=1 FAIL_BUILD=1
  expect "failed build" 1 old no
  run SKEIN_ASSUME_YES=1 FAIL_SWITCH=1
  expect "failed switch" 1 old yes
  says() { [[ $output == *"$1"* ]] || problem "skein-update-nixos does not say '$1': $output"; }
  run SKEIN_ASSUME_YES=1 REFUSE_SUDO=1 BOOTED=1
  expect "refused sudo" 1 old no
  says "was not changed"
  run SKEIN_ASSUME_YES=1 FAIL_SWITCH=1 BOOTED=1
  expect "installed, but with an error" 1 new yes
  says "is installed"
  run SKEIN_ASSUME_YES=1 INTERRUPT=1
  expect interrupt 130 old yes
  says "is as before"

  # Git may refuse the folder, so a .git entry alone decides
  printf '#!/bin/sh\nexit 128\n' >"$bin/git"
  local real ref
  real="$(cd "$flake" && pwd -P)"
  for ref in "path:$real" "$real/.git" "${real%/*}/.git"; do
    [[ $ref == path:* ]] || mkdir "$ref"
    run SKEIN_ASSUME_YES=0
    [[ $ref == path:* ]] && output=$ref || output=$real
    [[ $(<"$home/ref") == "$output" ]] || problem "skein-update-nixos, with $ref, builds $(<"$home/ref")"
    [[ $ref == path:* ]] || rmdir "$ref"
  done

  # A folder you named needs a flake.lock: nixos-rebuild would not use it
  rm -f "$flake/flake.lock" "$home/switched"
  output="$(HOME="$home" PATH="$bin:$PATH" SKEIN_ROOT="$root" SKEIN_NIXOS_FLAKE="$flake" SKEIN_ASSUME_YES=1 \
    bash libexec/skein-update-nixos </dev/null 2>&1)"
  status=$?
  [[ $status == 1 && ! -e $home/switched && ! -e $flake/flake.lock ]] ||
    problem "skein-update-nixos, SKEIN_NIXOS_FLAKE without a flake.lock: status $status, $output"
  says "nothing was changed"

  # Without a flake.lock it asks. Never on a machine whose own /etc/nixos has one.
  local answer
  if [[ ! -e /etc/nixos/flake.lock ]]; then
    for answer in 1 0; do
      rm -f "$home/switched"
      output="$(env -u SKEIN_NIXOS_FLAKE HOME="$home" PATH="$bin:$PATH" SKEIN_ROOT="$root" SKEIN_ASSUME_YES="$answer" \
        bash libexec/skein-update-nixos </dev/null 2>&1)"
      status=$?
      if ((answer)); then
        [[ $status == 0 && $(<"$home/switched") == "switch --upgrade" ]] ||
          problem "skein-update-nixos without a flake.lock, yes: status $status, $output"
      else
        [[ $status == 130 && ! -e $home/switched ]] ||
          problem "skein-update-nixos without a flake.lock, no: status $status, $output"
      fi
    done
  fi

  # skein-update leaves out what Nix owns, and ends quietly after a no
  ln -s "$root/lib" "$root/distro" "$fixture/"
  cp libexec/skein-update libexec/skein-update-system-pkgs "$fixture/libexec/"
  for cmd in git migrate cargo flatpak firmware nixos; do
    printf '#!/bin/sh\necho %s >>"$HOME/steps"\n' "$cmd" >"$fixture/libexec/skein-update-$cmd"
  done
  printf '#!/bin/sh\necho nixos >>"$HOME/steps"\nexit "${ANSWER:-0}"\n' >"$fixture/libexec/skein-update-nixos"
  printf '#!/bin/sh\necho core >>"$HOME/steps"\n' >"$fixture/libexec/skein-core-build"
  for cmd in skein-ai skein-hook systemd/skein-update-check; do printf '#!/bin/sh\n' >"$fixture/libexec/$cmd"; done
  chmod +x "$fixture"/libexec/skein-* "$fixture/libexec/systemd"/*
  printf 'ID=nixos\n' >"$dir/os-release"
  for answer in 0 130; do
    rm -f "$home/steps"
    # Into a file: the sudo keepalive would hold a pipe open
    env HOME="$home" PATH="$bin:$PATH" SKEIN_ROOT="$fixture" XDG_RUNTIME_DIR="$dir/run" ANSWER="$answer" \
      SKEIN_OS_RELEASE="$dir/os-release" bash "$fixture/libexec/skein-update" -y </dev/null >"$dir/log" 2>&1
    status=$?
    ((status == answer)) || problem "skein-update on NixOS gives $status, not $answer: $(<"$dir/log")"
    output="$(tr '\n' ' ' <"$home/steps")"
    if ((answer == 0)); then
      [[ $output == "git nixos cargo flatpak firmware " ]] || problem "skein-update on NixOS runs: $output"
    else
      [[ $output == "git nixos " ]] || problem "skein-update goes on after a no: $output"
      grep -q "failed to" "$dir/log" && problem "skein-update reports a no as a failure"
    fi
  done
}

check_distro() {
  local id name names pattern
  pattern='\bDISTRO_[A-Z0-9_]+|\bdistro_[a-z0-9_]+'
  # The names an adapter has to have are the first column of the table in distro/README.md
  mapfile -t names < <(grep '^|' distro/README.md | cut -d'|' -f2 | grep -oP "$pattern" | sort -u)
  ((${#names[@]})) || { problem "found no names in distro/README.md"; return; }
  for id in fedora arch cachyos nixos; do
    with_adapter "$id" adapter_is_complete "${names[@]}" || bad=1
  done
  for name in distro_pkg_install distro_pkg_install_ask distro_pkg_remove_ask distro_auth_enable distro_auth_disable; do
    with_adapter nixos "$name" 2>/dev/null && problem "NixOS unexpectedly allowed $name"
  done
  # Even a direct invocation must stop before prompting for privileges or touching the home.
  local home="$work/nixos-home" script output
  mkdir -p "$home/.local/share" "$home/bin"
  # Never expose historical migration scripts to a regression in the guard.
  local fixture="$home/.local/share/skein"
  mkdir -p "$fixture/migrations"
  ln -s "$root/lib" "$root/distro" "$fixture/"
  echo 'exit 1' >"$fixture/migrations/example.sh"
  printf 'ID=nixos\n' >"$work/os-release"
  printf '#!/bin/sh\ntouch "$HOME/sudo-called"\nexit 1\n' >"$home/bin/sudo"
  chmod +x "$home/bin/sudo"
  for script in install.sh libexec/skein-update-migrate libexec/skein-{setup,remove}-security-{fingerprint,fido2}; do
    if output=$(SKEIN_ROOT="$fixture" HOME="$home" XDG_RUNTIME_DIR="" SKEIN_OS_RELEASE="$work/os-release" PATH="$home/bin:$PATH" bash "$script" </dev/null 2>&1); then
      problem "$script ran on NixOS"
    fi
    [[ $output == *"NixOS"* ]] || problem "$script did not explain how to use NixOS"
  done
  [[ ! -e $home/sudo-called && ! -e $home/skein-install.log ]] || problem "NixOS guard ran too late"
  with_adapter nobara true 2>/dev/null && problem "Nobara is not refused"
  nixos_updates
  nixos_upgrade

  while IFS= read -r name; do
    [[ " ${names[*]} DISTRO_ID DISTRO_DIR distro_list " == *" $name "* ]] ||
      problem "$name is used, but is not in distro/README.md"
  done < <(git grep -hoIP "$pattern" -- bin config default install install.sh lib libexec ':!lib/distro.sh' | sort -u)

  # Migrations are history, boot.sh runs before there is an adapter, and comments may say anything
  if git grep -nIP '^(?!\s*(#|//)).*(?<![\w.-])(dnf5?|rpm|pacman|yay|paru|authselect)\s+-?[a-z]' \
    -- bin config default install install.sh lib libexec ':!*.md' ':!default/zsh/plugins'; then
    problem "a package manager is named outside distro/"
  fi
}

# What a package manager would install: the files Git knows, read-only, and a version instead of Git
installed_copy() { # <folder>
  mkdir -p "$1"
  git ls-files -z --cached --others --exclude-standard | while IFS= read -r -d '' file; do
    [[ -e $file || -L $file ]] && printf '%s\0' "$file"
  done | tar -c --null -T - | tar -x -C "$1"
  echo "test-version" >"$1/version"
  chmod -R a-w "$1"
}

check_hypr() {
  need lua jq || return
  mkdir -p "$work/hypr/home" "$work/hypr/run"
  HOME="$work/hypr/home" XDG_RUNTIME_DIR="$work/hypr/run" SKEIN_PATH="$root" lua tests/hypr.lua || bad=1
  need tmux cc || return
  bash tests/tmux.sh || bad=1
}

check_editor() {
  need nvim git gawk timeout || return
  bash tests/editor.sh || bad=1
}

check_paths() {
  # Left out, because NixOS declares these itself: the login screen's setup, the boot splash, new users and the
  # shell's completion files. The NVIDIA check looks for the libraries of Fedora and Arch.
  if git grep -nIP '^(?!\s*(#|//)).*(/usr/(?!bin/env )|/bin/bash)' -- bin config default lib libexec \
    ':!config/hypr/.luarc.json' ':!default/bash/init' ':!default/bash/shell' ':!default/plymouth' \
    ':!libexec/skein-greeter' ':!libexec/skein-refresh-plymouth' ':!libexec/skein-user-add' \
    ':!libexec/skein-update-system-pkgs' ':!lib/data-dirs.sh' ':!libexec/skein-icon-pack' \
    ':!config/quickshell/skein/Dock.qml' ':!default/zsh/plugins'; then
    problem "use the program's name, or lib/data-dirs.sh for data"
  fi
  if git grep -nIE '^#! ?(/usr)?/bin/bash'; then
    problem "start scripts with #!/usr/bin/env bash"
  fi

  # Data is found in a folder only XDG_DATA_DIRS names, and one that does not exist is no problem
  mkdir -p "$work/data/icons/only-here"
  [[ "$(HOME="$work" XDG_DATA_DIRS="/nowhere:$work/data/" bash -euc 'source lib/data-dirs.sh; skein_data_find icons/only-here')" == \
    "$work/data/icons/only-here" ]] || problem "XDG_DATA_DIRS is not searched"
}

check_package() {
  local copy="$work/package" output
  installed_copy "$copy"
  [[ "$("$copy/libexec/skein-version")" == test-version ]] || problem "skein-version does not print the package's version"
  output="$(HOME="$work" "$copy/libexec/skein-update-git" 2>&1)" || problem "skein-update-git fails: $output"
  [[ $output == *"installed by a package"* ]] || problem "skein-update-git does not leave updating to the package"
  output="$("$copy/libexec/skein-core-build" 2>&1)" || problem "skein-core-build fails: $output"
  [[ $output == *"installed by a package"* ]] || problem "skein-core-build does not leave building to the package"
  output="$("$copy/libexec/skein-version-branch" 2>&1)" && problem "skein-version-branch finds a branch: $output"
  return 0
}

# Runs a script as a normal user with an empty home, where Skein is read-only
in_empty_home() { # <script>
  need jq flock cmp || return
  local name="${1%-session.sh}"
  local copy="$work/$name-package" home="$work/$name-home" stubs="$work/$name-stubs" cmd output as_user=()
  installed_copy "$copy"
  # Nothing of a real session or login screen may change when this runs on a desktop
  mkdir -p "$stubs" "$home/.local/share" "$home/.claude"
  for cmd in gsettings gtk-update-icon-cache hyprctl killall localectl notify-send pkill qs sudo systemctl tmux update-desktop-database; do
    printf '#!/bin/sh\n' >"$stubs/$cmd"
  done
  printf '#!/bin/sh\nexit 1\n' >"$stubs/pgrep"
  chmod +x "$stubs"/*
  chmod u+w "$copy/libexec/skein-greeter"
  printf '#!/bin/sh\n' >"$copy/libexec/skein-greeter"
  chmod a-w "$copy/libexec/skein-greeter"
  ln -s "$copy" "$home/.local/share/skein"
  echo '{"statusLine": {"type": "command", "command": "my-status-line"}}' >"$home/.claude/settings.json"

  # Read-only means nothing to root
  if ((EUID == 0)); then
    need setpriv || return
    chmod a+x "$work"
    chown -R 65534:65534 "$home"
    as_user=(setpriv --reuid=65534 --regid=65534 --clear-groups)
  fi
  output="$("${as_user[@]}" env -i HOME="$home" PATH="$copy/bin:$stubs:$PATH" LANG=C.UTF-8 TMPDIR="$home" \
    bash "$root/tests/$1" "$copy" 2>&1)" || { echo "$output" | tail -n 30; bad=1; }
}

# The migration that brings the cursor, with stand-ins: the login screen's step is only called
cursor_migration() {
  local dir="$work/cursor" stub home env_file gtk case
  local fixture="$dir/skein"
  mkdir -p "$dir/bin" "$fixture/libexec"
  ln -s "$root/default" "$fixture/default"
  printf '#!/bin/sh\n[ "$1" = get ] && cat "$HOME/gtk" || echo "\047$4\047" >"$HOME/gtk"\n' >"$dir/bin/gsettings"
  for stub in sudo skein-state; do printf '#!/bin/sh\necho "$*" >>"$HOME/%s"\n' "$stub" >"$dir/bin/$stub"; done
  printf '#!/bin/sh\necho "$*" >>"$HOME/greeter"\n' >"$fixture/libexec/skein-greeter"
  chmod +x "$dir/bin"/* "$fixture/libexec/skein-greeter"

  for case in normal own link picked; do
    home="$dir/$case" env_file="$dir/$case/.config/uwsm/env"
    mkdir -p "${env_file%/*}"
    echo "'Adwaita'" >"$home/gtk"
    [[ $case != picked ]] || echo "'Bibata'" >"$home/gtk"
    printf '# XCURSOR_THEME\nexport XCURSOR_SIZE=24\nexport A=1\n' >"$env_file"
    [[ $case != own ]] || echo 'export XCURSOR_THEME=mine' >>"$env_file"
    [[ $case != link ]] || { mv "$env_file" "$home/managed" && ln -s "$home/managed" "$env_file"; }
    cp "$env_file" "$home/before"
    for _ in 1 2; do
      env HOME="$home" PATH="$dir/bin:$PATH" SKEIN_PATH="$fixture" bash migrations/1799000000.sh >/dev/null ||
        problem "the cursor migration fails ($case)"
    done
    [[ -L $home/.local/share/icons/capitaine-cursors/cursors/default || -f $home/.local/share/icons/capitaine-cursors/cursors/default ]] ||
      problem "the cursor migration installs no theme ($case)"
    [[ ! -e $home/.local/share/icons/capitaine-cursors/capitaine-cursors && $(<"$home/greeter") == $'upgrade\nupgrade' ]] ||
      problem "the cursor migration, run twice ($case)"
    gtk="'Adwaita'"
    [[ $case != picked ]] || gtk="'Bibata'"
    if [[ $case == normal ]]; then
      gtk="'capitaine-cursors'"
      [[ $(<"$env_file") == $'# XCURSOR_THEME\nexport XCURSOR_SIZE=24\nexport XCURSOR_THEME=capitaine-cursors\nexport A=1' &&
        $(<"$home/skein-state") == "set relaunch-required" ]] || problem "the cursor migration does not add the theme once"
    else
      [[ $case != link ]] || gtk="'capitaine-cursors'"
      cmp -s "$env_file" "$home/before" && [[ ! -e $home/skein-state ]] ||
        problem "the cursor migration changes an env file that is not its to change ($case)"
    fi
    [[ $case != link || -L $env_file ]] || problem "the cursor migration replaces a link"
    [[ $(<"$home/gtk") == "$gtk" ]] || problem "the cursor migration leaves GTK at $(<"$home/gtk") ($case)"
  done
}

# skein-greeter upgrade, on a copy that names a made-up greetd config and login screen
greeter_upgrade() {
  local dir="$work/greeter" config command
  config="$dir/config.toml"
  mkdir -p "$dir/bin"
  sed "s|^dir=.*|dir=$dir/screen|; s|/etc/greetd/config.toml|$config|" libexec/skein-greeter >"$dir/skein-greeter"
  # "sudo sed -i <script> <file>", without -i, which differs on a Mac
  printf '#!/bin/sh\nsed "$3" "$4" >"$4.new" && mv "$4.new" "$4"\n' >"$dir/bin/sudo"
  chmod +x "$dir/bin/sudo" "$dir/skein-greeter"
  echo 'ID=fedora' >"$dir/os-release"
  upgrade() {
    printf 'vt = 1\ncommand = "%s"\n' "$1" >"$config"
    env HOME="$dir" PATH="$dir/bin:$PATH" SKEIN_PATH="$root" SKEIN_OS_RELEASE="$dir/os-release" \
      "$dir/skein-greeter" upgrade || problem "skein-greeter upgrade fails"
  }
  command="cage -s -- env QT_WAYLAND_DISABLE_WINDOWDECORATION=1 quickshell -p $dir/screen"
  upgrade "$command"
  [[ $(<"$config") == $'vt = 1\ncommand = "env XCURSOR_THEME=capitaine-cursors '*" $command\"" ]] ||
    problem "skein-greeter upgrade keeps the old command: $(<"$config")"
  upgrade "$command --mine"
  [[ $(<"$config") == $'vt = 1\ncommand = "'"$command --mine\"" ]] ||
    problem "skein-greeter upgrade changes a command that is yours: $(<"$config")"
}

# A dismissed password window must reach Settings as a failure; a missing notification must not
user_scripts() {
  local dir="$work/users" script status
  mkdir -p "$dir/bin" "$dir/libexec"
  cp libexec/skein-user-fullname libexec/skein-user-admin libexec/skein-user-delete "$dir/libexec"
  printf '#!/bin/sh\nexit 0\n' >"$dir/libexec/skein-greeter"
  printf '#!/bin/sh\nexit "$PKEXEC"\n' >"$dir/bin/pkexec"
  printf '#!/bin/sh\necho >>"%s"\nexit 1\n' "$dir/notified" >"$dir/bin/notify-send"
  # uid 1000 for the account to delete, which is not the one running this
  printf '#!/bin/sh\n[ "$1" = -un ] && echo me || echo 1000\n' >"$dir/bin/id"
  chmod +x "$dir/bin"/* "$dir/libexec"/*

  for script in "fullname someone Name" "admin someone on" "delete someone"; do
    for status in 126 0; do
      rm -f "$dir/notified"
      # shellcheck disable=SC2086
      env HOME="$dir" PKEXEC="$status" PATH="$dir/bin:$PATH" bash "$dir/libexec/skein-user-"$script >/dev/null 2>&1
      [[ $? == "$status" ]] || problem "skein-user-${script%% *} does not end with pkexec's $status"
      [[ $status == 0 || ! -e $dir/notified ]] || problem "skein-user-${script%% *} reports success after a failure"
    done
  done
}

check_state() {
  in_empty_home state-session.sh
  cursor_migration
  greeter_upgrade
  user_scripts
}

check_zsh() {
  need zsh || return
  local copy="$work/zsh-package"
  installed_copy "$copy"
  bash tests/zsh.sh "$copy" "$work" || bad=1
}

check_desktop() {
  need jq python3 || return
  bash tests/desktop.sh || bad=1
  bash tests/search.sh || bad=1
  python3 tests/settings-index.py || bad=1
}

check_ai() {
  # A package of Skein brings its own skein-core, which is then found in PATH
  need go || return
  mkdir -p "$work/ai-stubs"
  (cd core && CGO_ENABLED=0 go build -buildvcs=false -o "$work/ai-stubs/skein-core" .) || { bad=1; return; }
  in_empty_home ai-session.sh

  local skill
  for skill in default/agents/skills/*/; do
    [[ -f ${skill}SKILL.md && ! -L ${skill}SKILL.md ]] || problem "${skill}SKILL.md is not a file"
  done

  # Agents do what a prompt says, and a prompt can hold text from a crash or a log
  if git grep -nE -e '--(yolo|auto|trust|allow-all|auto-approve|approve-for-me|full-auto|sysadmin|dangerously-[a-z-]+)\b' \
    -e '--(permission|approval)-mode' -e 'crush run "' -- bin config default install lib libexec ':!default/zsh/plugins' | grep -v 'skein-greeter'; then
    problem "an agent is started without its normal questions"
  fi
}

check_core() {
  need go || return
  local unformatted
  unformatted="$(gofmt -l core tests/usage)" || bad=1
  [[ -z $unformatted ]] || problem "not formatted with gofmt: $unformatted"
  (cd core && go vet ./... && go test ./...) || bad=1

  # The project that tasks are measured with
  local task
  for task in edit feature money investigation tickets; do
    tests/usage/run.sh --prepare "$work/usage-$task" "$task" || { bad=1; continue; }
    (cd "$work/usage-$task/shop" && go vet ./... && go test ./...) >"$work/usage.txt" 2>&1 ||
      { cat "$work/usage.txt"; problem "tests/usage: the project for $task is broken"; }
    [[ -d tests/usage/checks/$task ]] || continue
    cp "tests/usage/checks/$task/check_test.go" "$work/usage-$task/shop/"
    (cd "$work/usage-$task/shop" && go test .) &>/dev/null && problem "tests/usage: $task passes before the work is done"
  done

  # A checkout builds it into bin/
  local copy="$work/core-checkout" output
  installed_copy "$copy"
  chmod -R u+w "$copy"
  mkdir "$copy/.git"
  output="$("$copy/libexec/skein-core-build" 2>&1)" || problem "skein-core-build fails: $output"
  "$copy/bin/skein-core" --help >/dev/null || problem "the built skein-core does not run"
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
  local runtime="$work/run" home="$work/home" log="$work/qs.log" skein="$work/skein"
  mkdir -p "$home/.local/share" "$home/.config/quickshell"
  mkdir -m 700 "$runtime"
  installed_copy "$skein"
  # Tells when the shell asks skein-core for the agents' usage, and for the list of agents
  chmod u+w "$skein/libexec/skein-agent-core"
  cat >"$skein/libexec/skein-agent-core" <<'STUB'
#!/bin/sh
case "$1" in
usage)
  touch "$HOME/asked"
  echo '[{"schema_version":1,"id":"claude","name":"Claude Code","plan":null,"limits":[],"limits_unknown":"not_set_up","days":null,"models":null,"usage_unknown":"unreadable"}]'
  ;;
agents)
  touch "$HOME/asked-core"
  echo '[{"schema_version":1,"id":"claude","name":"Claude Code","version":"1.0.0","installed":"yes","managed_by":"mise","capabilities":{}},{"schema_version":1,"id":"codex","name":"Codex","version":null,"installed":"no","capabilities":{}}]'
  ;;
esac
STUB
  chmod a-w "$skein/libexec/skein-agent-core"
  touch "$work/installed"
  ln -s "$skein" "$home/.local/share/skein"
  cp -r config/quickshell/skein "$home/.config/quickshell/skein"
  echo 'output HEADLESS-1 resolution 1920x1080' >"$work/sway.conf"

  # Nothing of the session this is started from: its screen, its settings, its programs
  env -i PATH="$PATH" HOME="$home" XDG_RUNTIME_DIR="$runtime" LANG=C.UTF-8 QT_QPA_PLATFORM=wayland CI="${CI:-}" \
    WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman LIBGL_ALWAYS_SOFTWARE=1 \
    dbus-run-session bash "$root/tests/shell-session.sh" "$work" || bad=1

  # Root may write to read-only files, so look for changes
  if find "$skein" -newer "$work/installed" | grep .; then
    problem "the shell changed Skein's own files"
  fi

  # A mistake inside a function does not stop the shell, it only logs it
  if grep -E 'ReferenceError|TypeError|SyntaxError|is not a type|Failed to load' "$log"; then
    problem "the shell logged errors in its code"
  fi
  ((bad)) && [[ -f $log ]] && { echo "  --- the shell's log"; tail -n 40 "$log"; }
}

checks=("$@")
token_files=()
if [[ $1 == tokens ]]; then
  checks=(tokens)
  token_files=("${@:2}")
fi
((${#checks[@]})) || checks=(scripts data qml distro paths package hypr editor state ai core zsh desktop packages shell)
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
