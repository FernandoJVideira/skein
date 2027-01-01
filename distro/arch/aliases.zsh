(( $+commands[pacman] )) || return 0

alias update='sudo pacman -Syu'
alias install='sudo pacman -S'
alias search='pacman -Ss'
alias remove='sudo pacman -Rns'
alias pkglist='pacman -Qqe'
alias orphans='sudo pacman -Rns $(pacman -Qtdq)'
alias cleanup='sudo pacman -Sc'

if (( $+commands[yay] )); then
  alias yayu='yay -Syu'
  alias yays='yay -Ss'
fi
(( $+commands[zeditor] )) && alias zed='zeditor'
true
