# The aliases and functions of Bash, shared. Those below win on a clash.
source $SKEIN_PATH/default/bash/aliases
source $SKEIN_PATH/default/bash/functions

if (( $+commands[eza] )); then
  alias ls='eza --icons=always'
  alias ll='eza -lh --icons --git'
  alias la='eza -lah --icons --git'
  alias tree='eza --tree --icons'
  (( $+functions[compdef] )) && compdef eza=ls
fi

(( $+commands[bat] )) && alias cat='bat'

alias diff='diff --color=auto'
alias df='df -h'
alias sz='source ~/.zshrc'
alias ssh='TERM=xterm-256color ssh'
(( $+commands[curl] )) && alias myip='curl -s ifconfig.me; echo'

alias -- -='cd -'

if (( $+commands[lf] )); then
  lf() { # follow lf's last folder
    local tmp dir
    tmp=$(mktemp)
    command lf -last-dir-path="$tmp" "$@"
    if [ -f "$tmp" ]; then
      dir=$(command cat "$tmp")
      rm -f "$tmp"
      [ -d "$dir" ] && [ "$dir" != "$(pwd)" ] && cd "$dir"
    fi
  }
fi

# With Skein's AI integration on, c is the coding agent from Bash's aliases
[[ -f ~/.local/state/skein/toggles/ai ]] || alias c='clear'
(( $+commands[zoxide] )) && alias j='z'
(( $+commands[nvim] )) && alias vim='nvim'
(( $+commands[zed] )) && alias zd='zed .'

if (( $+commands[git] )); then
  alias glog='PAGER="less -F -X" git log'
  alias gadog='PAGER="less -F -X" git log --all --decorate --oneline --graph'
fi

# Package aliases of this distribution. lib/distro.sh is Bash, so Bash finds the adapter.
() {
  local dir
  dir=$(bash -c '. "$1/lib/distro.sh" && printf %s "$DISTRO_DIR"' bash "$SKEIN_PATH" 2>/dev/null)
  if [[ -n $dir && -r $dir/aliases.zsh ]]; then
    source $dir/aliases.zsh
  fi
}
