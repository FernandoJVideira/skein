autoload -Uz compinit
() {
  local cache=${XDG_CACHE_HOME:-$HOME/.cache}/zsh
  [[ -d $cache ]] || mkdir -p $cache
  compinit -d $cache/zcompdump
}
# skeinctl and skein-exec, from Bash's completions
autoload -Uz bashcompinit && bashcompinit
source $SKEIN_PATH/default/bash/completions

if (( $+commands[fzf] )); then
  # fzf-tab draws the menu, so zsh's own must be off
  zstyle ':completion:*' menu no
  if (( $+commands[eza] )); then
    zstyle ':fzf-tab:complete:(cd|z|zi|__zoxide_z):*' fzf-preview 'eza -1 --color=always $realpath'
  fi
  # Group switching keys that don't clash with typing
  zstyle ':fzf-tab:*' switch-group '<' '>'
else
  zstyle ':completion:*' menu select
fi

# Lowercase input matches upper and lower
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'
