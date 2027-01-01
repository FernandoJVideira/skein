# Skein's NvChad setup, copied once: from then on the files are yours
if [[ ! -e $HOME/.config/nvim && ! -L $HOME/.config/nvim ]]; then
  mkdir -p "$HOME/.config"
  cp -r --no-preserve=mode "$HOME"/.local/share/skein/default/nvchad "$HOME"/.config/nvim
fi
