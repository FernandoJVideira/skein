_skein_bindkeys() {
  # Ctrl+Right, Ctrl+Left: one word
  bindkey '^[[1;5C' forward-word
  bindkey '^[[1;5D' backward-word

  # Ctrl+F: fzf file picker (no hidden files)
  # Not $+commands: zsh-vi-mode calls this with a local variable of that name
  command -v fzf >/dev/null && bindkey '^F' _fzf_file_no_hidden

  # Tab: fzf-tab (zsh-vi-mode's init would otherwise put back the stock completion)
  (( $+widgets[fzf-tab-complete] )) && bindkey '^I' fzf-tab-complete

  # Ctrl+\: toggle autosuggestions
  bindkey '^\' autosuggest-toggle

  # Up, Down: history search by substring. Terminals send either sequence.
  bindkey '^[[A' history-substring-search-up
  bindkey '^[[B' history-substring-search-down
  bindkey '^[OA' history-substring-search-up
  bindkey '^[OB' history-substring-search-down
}

if [[ -f $HOME/.local/state/skein/toggles/zsh-vi-mode ]]; then
  # Cursor shape per vi mode
  ZVM_INSERT_MODE_CURSOR=$ZVM_CURSOR_BEAM
  ZVM_NORMAL_MODE_CURSOR=$ZVM_CURSOR_BLOCK
  ZVM_VISUAL_MODE_CURSOR=$ZVM_CURSOR_BLOCK

  # Disable command mode line highlight
  ZVM_VI_HIGHLIGHT_BACKGROUND=none
  ZVM_VI_HIGHLIGHT_FOREGROUND=none
  ZVM_VI_HIGHLIGHT_EXTRASTYLE=none

  # zsh-vi-mode resets all bindings on its first prompt, so they are set from its hook
  zvm_after_init() { _skein_bindkeys }
fi
