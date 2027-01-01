#!/usr/bin/env bash
set -euo pipefail

# The nested menu is gone, so your own changes to it are no longer read. The hashes are of every
# menu.sh that Skein shipped.
extensions="$HOME/.config/skein/extensions/menu.sh"
if [[ -f $extensions ]]; then
  case $(sha256sum <"$extensions") in
  41392460ecd0e9c6da7aa8a30760fb71fc782fae4330d9c91310a9a031f6dc25* | \
    a1cfa8611bf4d9a91c11e3a184bbe535d1819a823f5f88a4a95ed354349b0bee* | \
    36201a03ae12a289c11c098ed8e33af04b7ea56905bd3cdb429577f047d1c1bb*) ;;
  *)
    echo "Skein does not read $extensions any more."
    echo "Put your own entries in ~/.config/skein/menu-items, one \"Label<TAB>command\" per line, and they show in the menu under the logo."
    ;;
  esac
fi

# The bar in your own folder is a copy, which only a refresh brings up to date. A failure must not leave
# this migration to run again.
"$SKEIN_PATH/libexec/skein-refresh-bar" ||
  echo "Warning: the bar was not refreshed. Run 'skein-exec skein-refresh-bar' from the desktop." >&2
