if [[ ${TERM:-} != (dumb|linux) && ${PROMPT_STYLE:-starship} == starship ]] && (( $+commands[starship] )); then
  export VIRTUAL_ENV_DISABLE_PROMPT=1
  FUNCNEST=100
  eval "$(starship init zsh)"
fi
