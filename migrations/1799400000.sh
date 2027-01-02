#!/usr/bin/env bash
set -euo pipefail

# The bar's files are copies on Fedora, Arch and CachyOS
"$SKEIN_PATH/libexec/skein-refresh-bar" ||
  echo "Warning: the bar was not refreshed. Run 'skein-exec skein-refresh-bar' from the desktop." >&2
