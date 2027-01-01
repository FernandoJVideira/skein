#!/usr/bin/env bash
# Update only untouched copies of the old branding. Home Manager owns symlinks.
set -euo pipefail

matches_default() {
  [[ -f $1 && -w $1 && ! -L $1 ]] && [[ $(sha256sum < "$1") == "$2  -" ]]
}

about="$HOME/.config/skein/branding/about.txt"
if matches_default "$about" 48dc26ea676f29d9b37be32622a9d220e8a39c2545c38cbfc9ec19f8f629e98b; then
  cp "$SKEIN_PATH/icon.txt" "$about"
fi

page=config/quickshell/skein/AboutPage.qml
if [[ -f $SKEIN_PATH/$page ]] && matches_default "$HOME/.$page" 5e6f1eec96757a0f15702b1f169319bf282a971ea40789c394bad48944755c85; then
  cp "$SKEIN_PATH/$page" "$HOME/.$page"
  "$SKEIN_PATH/libexec/skein-restart-bar"
fi
