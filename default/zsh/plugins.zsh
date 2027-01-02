# fzf-tab has to load after compinit and before anything that wraps ZLE widgets
() {
  local plugins=$SKEIN_PATH/default/zsh/plugins

  (( $+commands[fzf] )) && source $plugins/fzf-tab/fzf-tab.plugin.zsh
  source $plugins/zsh-autosuggestions/zsh-autosuggestions.plugin.zsh
  source $plugins/zsh-history-substring-search/zsh-history-substring-search.plugin.zsh
  if [[ -f $HOME/.local/state/skein/toggles/zsh-vi-mode ]]; then
    # It would otherwise compile itself next to its own file
    ZVM_AUTO_COMPILE=false
    source $plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh
  fi

  # fast-syntax-highlighting downloads its second theme unless the file is there
  typeset -g FAST_WORK_DIR=${FAST_WORK_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/fsh}
  [[ -d $FAST_WORK_DIR ]] || mkdir -p $FAST_WORK_DIR
  [[ -e $FAST_WORK_DIR/secondary_theme.zsh ]] ||
    command cat $plugins/fast-syntax-highlighting/share/free_theme.zsh >$FAST_WORK_DIR/secondary_theme.zsh
}
# Outside the function: the highlighter declares globals
source $SKEIN_PATH/default/zsh/plugins/fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh

[[ -f $HOME/.local/state/skein/toggles/zsh-vi-mode ]] || _skein_bindkeys
