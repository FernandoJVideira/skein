#!/usr/bin/env bash

# The part of tests/check.sh that starts the real zsh with an empty home, from a read-only copy of Skein,
# and chooses a shell with stand-ins for the system's commands.

set -eo pipefail
skein="$1"
dir="$2/zsh"
home="$dir/home" stubs="$dir/stubs"
fail() { echo "  $*" >&2; exit 1; }

mkdir -p "$home/.local/share" "$home/.local/state/skein/toggles" "$stubs"
ln -s "$skein" "$home/.local/share/skein"
touch "$dir/start"

stub() { # <name> <body>
  printf '#!/bin/sh\n%s\n' "$2" >"$stubs/$1"
  chmod +x "$stubs/$1"
}
# A download would show up here
for cmd in git curl wget; do stub "$cmd" "echo $cmd \"\$*\" >>'$dir/downloads'; exit 1"; done
for cmd in fd eza bat zoxide nvim mise fastfetch dnf sudo; do stub "$cmd" 'exit 0'; done
# The part of "fzf --zsh" that takes Ctrl+R, and a Starship that says it started
stub fzf '[ "$1" != --zsh ] || printf "%s\n" "fzf-history-widget() { }" "zle -N fzf-history-widget" \
  "for map in emacs viins vicmd; do bindkey -M \$map \"^R\" fzf-history-widget; done"'
stub starship '[ "$1" != init ] || echo STARSHIP_STARTED=1'
echo 'ID=fedora' >"$dir/os-release"
cp "$skein/default/zshrc" "$home/.zshrc"

clean=(env -i HOME="$home" PATH="$stubs:$PATH" TERM=xterm-256color LANG=C.UTF-8 SKEIN_OS_RELEASE="$dir/os-release")

# Without a prompt, and with no ~/.zshrc.d
"${clean[@]}" zsh -d -i -c exit </dev/null >/dev/null 2>"$dir/err" || fail "zsh does not start: $(<"$dir/err")"
[[ ! -s $dir/err ]] || fail "zsh starts with errors: $(<"$dir/err")"

mkdir "$home/.zshrc.d"
echo 'FROM_ZSHRC_D=1' >"$home/.zshrc.d/mine"

cat >"$dir/report" <<'REPORT'
for key in '^[[A' '^[OA' '^[[B' '^[OB' '^I' '^F' '^[[1;5C' '^[[1;5D' '^\'; do bindkey "$key"; done
for option in appendhistory sharehistory histignoredups histignorespace histexpiredupsfirst histfindnodups autocd; do
  [[ -o $option ]] || print "unset $option"
done
alias ls ll c sz update
alias grep || print 'no grep alias'
bindkey -M main '^R'
print "starship=$STARSHIP_STARTED"
print "d=$FROM_ZSHRC_D history=$HISTSIZE main=${${(z)$(bindkey -lL main)}[3]}"
REPORT

# A real terminal: zsh-vi-mode only starts with the first prompt
cat >"$dir/drive" <<'DRIVE'
zmodload zsh/zpty
zpty -b shell "zsh -d -i 2>$1/err"
zpty -w shell "source $1/report >$1/out"
# Tab completes the line, which Ctrl+A turns into a print of it
zpty -w -n shell $'skeinctl them\t\C-aprint -r -- completion of \C-e >>'"$1/out; : >$1/done"$'\r'
for i in {1..300}; do
  while zpty -r -t shell junk 2>/dev/null; do :; done
  [[ -e $1/done ]] && break
  sleep 0.1
done
[[ -e $1/done ]] || exit 1
# Closing the terminal under a shell that is still drawing its prompt would be an error of its own
zpty -w shell exit
for i in {1..100}; do
  while zpty -r -t shell junk 2>/dev/null; do :; done
  zpty -t shell || break
  sleep 0.1
done
DRIVE

has() { grep -qxF -- "$1" "$dir/out" || fail "Vim keys $mode: missing '$1' in: $(<"$dir/out")"; }

for mode in off on; do
  rm -f "$dir/done" "$dir/out"
  [[ $mode == off ]] || touch "$home/.local/state/skein/toggles/zsh-vi-mode"
  "${clean[@]}" zsh -f "$dir/drive" "$dir" || fail "Vim keys $mode: no prompt: $(cat "$dir/err")"
  [[ ! -s $dir/err ]] || fail "Vim keys $mode: errors: $(<"$dir/err")"
  has '"^[[A" history-substring-search-up'
  has '"^[OA" history-substring-search-up'
  has '"^[[B" history-substring-search-down'
  has '"^[OB" history-substring-search-down'
  has '"^I" fzf-tab-complete'
  has '"^F" _fzf_file_no_hidden'
  has '"^[[1;5C" forward-word'
  has '"^[[1;5D" backward-word'
  grep -q ' autosuggest-toggle$' "$dir/out" || fail "Vim keys $mode: no autosuggestion toggle"
  has "ls='eza --icons=always'"
  has "ll='eza -lh --icons --git'"
  has 'c=clear'
  has 'completion of skeinctl theme'
  has "sz='source ~/.zshrc'"
  has "update='sudo dnf upgrade --refresh'"
  has 'no grep alias'
  has '"^R" fzf-history-widget'
  has 'starship=1'
  grep -q '^unset ' "$dir/out" && fail "Vim keys $mode: $(grep '^unset ' "$dir/out")"
  [[ $mode == off ]] && main=emacs || main=viins
  has "d=1 history=100000 main=$main"
done
[[ ! -e $dir/downloads ]] || fail "zsh downloads: $(<"$dir/downloads")"

# Another prompt style than Starship's turns it off
[[ $("${clean[@]}" PROMPT_STYLE=plain zsh -d -i -c 'print "x$STARSHIP_STARTED"' </dev/null 2>&1) == x ]] ||
  fail "Starship starts with PROMPT_STYLE=plain"

# With the AI integration on, c stays the coding agent
touch "$home/.local/state/skein/toggles/ai"
[[ $("${clean[@]}" zsh -d -i -c 'alias c' </dev/null 2>&1) == c=opencode ]] || fail "c is not the agent with AI on"
rm "$home/.local/state/skein/toggles/ai"

# skein-exec completes too
# shellcheck disable=SC2016
output="$("${clean[@]}" zsh -d -i -c 'COMP_WORDS=(skein-exec skein-ai) COMP_CWORD=1
  emulate -L ksh; _skein_exec_completion; print -r -- "${COMPREPLY[*]}"' </dev/null 2>&1)"
[[ $output == *skein-ai* ]] || fail "skein-exec does not complete: $output"

# Your own ZDOTDIR wins over Skein's ~/.zshrc
mkdir -p "$home/.config/zsh"
echo 'export ZDOTDIR="$HOME/.config/zsh"' >"$home/.zshenv"
echo 'MINE=1' >"$home/.config/zsh/.zshrc"
# shellcheck disable=SC2016
output="$("${clean[@]}" zsh -d -i -c 'print "$MINE,$SKEIN_PATH,$+functions[_skein_bindkeys]"' </dev/null 2>&1)"
[[ $output == 1,,0 ]] || fail "with your own ZDOTDIR: $output"
rm "$home/.zshenv"

# The functions of Bash work in both shells
for file in "$skein"/default/bash/{envs,aliases,functions,fns/*}; do
  bash -n "$file" || fail "bash cannot read $file"
  zsh -n "$file" || fail "zsh cannot read $file"
done
stub ssh "echo \"\$*\" >>'$dir/ssh'"
"${clean[@]}" zsh -d -i -c 'unalias ssh; source $SKEIN_PATH/default/bash/fns/ssh-port-forwarding; fip host 80
  echo n | format-drive /dev/none name' >"$dir/out" 2>&1 || true
[[ $(<"$dir/ssh") == "-f -N -L 80:localhost:80 host" ]] || fail "fip in zsh runs: $(<"$dir/ssh")"
grep -q 'continue' "$dir/out" || fail "format-drive does not ask in zsh: $(<"$dir/out")"

# fastfetch, which only runs in a terminal
stub fastfetch "echo \"\$*\" >'$dir/fastfetch'"
fetch() {
  rm -f "$dir/fastfetch"
  # shellcheck disable=SC2016
  "${clean[@]}" zsh -f -c 'zmodload zsh/zpty; zpty shell "zsh -d -i -c exit"; while zpty -r shell line; do :; done'
  cat "$dir/fastfetch"
}
own="--config $home/.local/share/skein/config/fastfetch/config.jsonc"
[[ $(fetch) == "$own --file $home/.local/share/skein/icon.txt" ]] || fail "fastfetch without a logo: $(fetch)"
mkdir -p "$home/.config/skein/branding" "$home/.config/fastfetch"
touch "$home/.config/skein/branding/about.txt"
[[ $(fetch) == "$own" ]] || fail "fastfetch without a configuration: $(fetch)"
touch "$home/.config/fastfetch/config.jsonc"
[[ -z $(fetch) ]] || fail "your fastfetch configuration is not used: $(fetch)"

# skein-shell
echo /bin/bash >"$dir/login"
printf '# shells\n/bin/bash\n/usr/bin/zsh\n' >"$dir/shells"
stub getent "echo \"me:x:1:1::$home:\$(cat '$dir/login')\""
stub pkexec "[ -z \"\$CANCEL\" ] || exit 126; echo \"\$3\" >'$dir/login'"
choose() { # [<variable>=<value>...] -- <shell>...
  local env=()
  while [[ $1 != -- ]]; do
    env+=("$1")
    shift
  done
  shift
  "${clean[@]}" SKEIN_SHELLS="$dir/shells" "${env[@]}" bash "$skein/libexec/skein-shell" "$@" 2>&1
}
rm "$home/.zshrc"
output="$(choose CANCEL=1 -- zsh)" && fail "a cancelled change succeeds: $output"
[[ $(choose --) == bash ]] || fail "a cancelled change changes the shell"
choose -- zsh >/dev/null || fail "choosing zsh fails"
[[ $(<"$dir/login") == /usr/bin/zsh && $(choose --) == zsh ]] || fail "the shell is not zsh"
cmp -s "$home/.zshrc" "$skein/default/zshrc" || fail "no ~/.zshrc is written"
echo mine >"$home/.zshrc"
choose -- zsh >/dev/null || fail "choosing zsh again fails"
[[ $(<"$home/.zshrc") == mine ]] || fail "your ~/.zshrc is replaced"
rm "$home/.zshrc"
ln -s "$dir/nowhere" "$home/.zshrc"
choose -- zsh >/dev/null || fail "choosing zsh with a broken link fails"
[[ -L $home/.zshrc && ! -e $dir/nowhere ]] || fail "a broken ~/.zshrc link is replaced or followed"
choose -- bash >/dev/null && [[ $(<"$dir/login") == /bin/bash ]] || fail "choosing bash fails"
echo 'ID=nixos' >"$dir/nixos"
output="$(choose SKEIN_OS_RELEASE="$dir/nixos" -- zsh)" && fail "a read-only system is changed: $output"
[[ $output == *NixOS* && $(<"$dir/login") == /bin/bash ]] || fail "on a read-only system: $output"

# The installer backs up your ~/.zshrc, and leaves what a link points to
rm "$home/.zshrc"
echo mine >"$dir/dotfile"
ln -s "$dir/dotfile" "$home/.zshrc"
# Bash reads the system's bashrc, which resets PATH, when its input is a socket
"${clean[@]}" SKEIN_PATH="$skein" bash -ec 'source "$SKEIN_PATH/install/config/config.sh"' </dev/null >/dev/null ||
  fail "the installer's configs fail"
backup=("$home"/.config/skein-backup/*/zshrc)
[[ -L ${backup[0]} && $(<"$dir/dotfile") == mine ]] || fail "the installer does not keep your ~/.zshrc"
[[ ! -L $home/.zshrc ]] && cmp -s "$home/.zshrc" "$skein/default/zshrc" || fail "the installer writes no ~/.zshrc"

# The prompt is the theme's, unless you chose your own
themed="$home/.config/skein/current/theme/starship.toml"
prompt_config() { # [<variable>=<value>]
  # shellcheck disable=SC2016
  "${clean[@]}" "$@" bash -c 'source "$HOME/.local/share/skein/default/bash/envs"; echo "${STARSHIP_CONFIG:-none}"' </dev/null
}
[[ $(prompt_config) == none ]] || fail "a prompt without a theme file: $(prompt_config)"
mkdir -p "${themed%/*}"
touch "$themed"
[[ $(prompt_config) == "$themed" ]] || fail "not the theme's prompt: $(prompt_config)"
# shellcheck disable=SC2016
[[ $("${clean[@]}" zsh -d -i -c 'print $STARSHIP_CONFIG' </dev/null 2>&1) == "$themed" ]] || fail "not the theme's prompt in zsh"
[[ $(prompt_config STARSHIP_CONFIG=/mine) == /mine ]] || fail "your STARSHIP_CONFIG is replaced"
touch "$home/.config/starship.toml"
[[ $(prompt_config) == none ]] || fail "your starship.toml is not used: $(prompt_config)"
rm "$home/.config/starship.toml"

# Every theme fills the template in, and Starship takes it without a warning
starship="$(command -v starship || true)"
[[ -n $starship ]] || echo "  starship not installed: rendered prompts not checked"
for colors in "$skein"/themes/*/colors.toml; do
  theme="${colors%/colors.toml}"
  next="$home/.config/skein/current/next-theme"
  rm -rf "$next"
  mkdir -p "$next"
  cp "$colors" "$next/"
  "${clean[@]}" bash "$skein/libexec/skein-theme-set-templates" </dev/null >/dev/null || fail "${theme##*/}: templates fail"
  [[ -s $next/starship.toml ]] && ! grep -qF '{{' "$next/starship.toml" || fail "${theme##*/}: no prompt"
  [[ -n $starship ]] || continue
  warnings="$("${clean[@]}" STARSHIP_CONFIG="$next/starship.toml" "$starship" prompt 2>&1 >/dev/null)"
  [[ -z $warnings ]] || fail "${theme##*/}: $warnings"
done

# The installer makes Zsh the login shell, at the path the system lists
stub sudo "echo \"\$*\" >>'$dir/sudo'"
login_shell() { # <lines of the shells file>
  printf '%s\n' "$@" >"$dir/shells"
  rm -f "$dir/sudo"
  # shellcheck disable=SC2016
  "${clean[@]}" SKEIN_SHELLS="$dir/shells" bash -ec 'source "$1/install/config/login-shell.sh"' bash "$skein" </dev/null
  cat "$dir/sudo" 2>/dev/null || true
}
[[ $(login_shell '# /bin/zsh' /bin/bash /usr/bin/zsh /bin/zsh) == "usermod -s /usr/bin/zsh $(id -un)" ]] ||
  fail "the login shell is set with: $(<"$dir/sudo")"
[[ -z $(login_shell '# /usr/bin/zsh' /bin/bash) ]] || fail "without Zsh: $(<"$dir/sudo")"

[[ -z $(find "$skein/" -newer "$dir/start") ]] || fail "Skein's own files changed"
