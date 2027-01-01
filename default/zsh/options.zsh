setopt AUTOCD
setopt NOBEEP
setopt NUMERIC_GLOB_SORT # sort file10 after file9, not after file1

# zsh picks vi keys by itself when EDITOR is nvim
[[ -f $HOME/.local/state/skein/toggles/zsh-vi-mode ]] || bindkey -e
