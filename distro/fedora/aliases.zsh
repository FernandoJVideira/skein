(( $+commands[dnf] )) || return 0

alias update='sudo dnf upgrade --refresh'
alias install='sudo dnf install -y'
alias search='dnf search'
alias remove='sudo dnf remove'
alias pkglist='dnf history userinstalled'
alias orphans='sudo dnf autoremove'
alias cleanup='sudo dnf clean packages'
