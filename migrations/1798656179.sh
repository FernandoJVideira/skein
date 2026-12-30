#!/usr/bin/env bash
# The lock screen takes the keyboard again after it disappeared and returned. Update only an untouched copy.
set -euo pipefail

file=config/quickshell/skein/Lock.qml
if [[ -f $HOME/.$file && -w $HOME/.$file && ! -L $HOME/.$file ]] &&
  [[ $(sha256sum <"$HOME/.$file") == "bc7c53f68e1f5a266fc65dcc47e8a9de1a2877f056bf28ba3abb8f7573c45f7f  -" ]]; then
  cp "$SKEIN_PATH/$file" "$HOME/.$file"
  "$SKEIN_PATH/libexec/skein-restart-bar"
fi
