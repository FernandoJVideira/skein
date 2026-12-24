#!/usr/bin/env bash
set -euo pipefail

# Skein's AI integration is now a setting (skein-ai, Settings > Agents). It stays on for those who use
# it: they chose a default agent, or let Skein read Claude's limits.
if "$SKEIN_PATH/libexec/skein-ai" is-on ||
  [[ -n "$("$SKEIN_PATH/libexec/skein-default-agent" 2>/dev/null || true)" ]] ||
  [[ "$(jq -r '.statusLine.command // empty' "$HOME/.claude/settings.json" 2>/dev/null || true)" == */agents/skein-claude-statusline ]]; then
  ai=on
else
  ai=off
fi

# The crash watcher and the shell now follow the setting
mkdir -p "$HOME/.config/systemd/user"
install -m 644 "$SKEIN_PATH/config/systemd/user/skein-crash-watch.service" "$HOME/.config/systemd/user/"
systemctl --user daemon-reload || true
"$SKEIN_PATH/libexec/skein-ai" "$ai"
"$SKEIN_PATH/libexec/skein-refresh-bar" || echo "Warning: could not refresh the shell; run skein-refresh-bar." >&2

echo "Skein's AI integration is $ai. You can change it in Settings > Agents."
