skein-exec skein-npm-install playwright playwright-cli
skein-exec skein-npm-install @kitlangton/ghui ghui

# Commands that download the agent when first used
if "$SKEIN_PATH/libexec/skein-ai" is-on; then
  skein-exec skein-npm-install @openai/codex codex
  skein-exec skein-npm-install @google/gemini-cli gemini
  skein-exec skein-npm-install @github/copilot copilot
  skein-exec skein-npm-install opencode-ai opencode
  skein-exec skein-npm-install @earendil-works/pi-coding-agent pi
fi
