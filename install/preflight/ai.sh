# Skein's AI integration is off unless you ask for it. Asked before the packages, which depend on it.
# SKEIN_AI=on or SKEIN_AI=off answers beforehand. A machine that has it on keeps it.
if [[ -n ${SKEIN_AI:-} ]]; then
  "$SKEIN_PATH/libexec/skein-ai" "$SKEIN_AI"
elif ! "$SKEIN_PATH/libexec/skein-ai" is-on && { : </dev/tty; } 2>/dev/null; then
  # install.sh pipes its output through tee, so talk to /dev/tty directly
  cat >/dev/tty <<'TEXT'

Skein can work with coding agents such as Claude Code, Codex or OpenCode: an Agents panel and
shortcut, Skein's skills for your agents, and a diagnosis when a program crashes. Turning it on
does not choose or sign in to an agent. You can change this later in Settings > Agents.
TEXT
  read -rp "Enable Skein AI integration? [y/N] " response </dev/tty 2>/dev/tty || response=""
  if [[ $response == [yY] || $response == [yY][eE][sS] ]]; then
    "$SKEIN_PATH/libexec/skein-ai" on
  fi
  unset response
fi
echo "AI integration: $("$SKEIN_PATH/libexec/skein-ai")"
