#!/usr/bin/env bash
set -euo pipefail

# The Control Center has rows instead of tiles, and the bar in your own folder is a copy. A failure must not
# leave this migration to run again.
"$SKEIN_PATH/libexec/skein-refresh-bar" ||
  echo "Warning: the bar was not refreshed. Run 'skein-exec skein-refresh-bar' from the desktop." >&2
