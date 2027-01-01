#!/usr/bin/env bash
set -euo pipefail

# The bar's list of items now decides alone what shows, and the default bar changed. Write the bar as it
# is today into shell.json: the old default when there is no own layout, without the items the
# controlCenter and notificationCenter switches hid.
# Not safe to run twice: afterwards a Control Center bar with its bell reads like a classic bar, whose
# bell was hidden. A migration runs once.

config="${XDG_CONFIG_HOME:-$HOME/.config}/skein/shell.json"
# A link stays a link, unless what it points to cannot be written
[[ -L $config && -w $config ]] && config="$(readlink -f "$config")"

data='{}'
# A file that cannot be read back holds settings: never replace it
if [[ -s $config ]] && ! data="$(jq -sec 'select(length == 1 and (.[0] | type) == "object") | .[0]' "$config" 2>/dev/null)"; then
  echo "Warning: $config is not a JSON object, so it is left as it is and the bar changes to the new default." >&2
else
  mkdir -p "$(dirname "$config")"
  jq '
    (.controlCenter == true) as $cc |
    (if $cc then
       ["agents", "bluetooth", "network", "audio", "display"] + (if .notificationCenter == false then ["notifications"] else [] end)
     else ["notifications"] end) as $hidden |
    .barLayout = ((.barLayout | objects) // {
        left: ["menu", "workspaces"],
        center: ["clock", "weather"],
        right: ["tray", "agents", "notifications", "controlcenter", "bluetooth", "network", "audio", "display", "cpu", "battery", "update"]
      } | {left, center, right} | map_values((arrays // []) - $hidden)) |
    (if .clockStyle | IN("day", "date", "time") then . else .clockStyle = "day" end) |
    del(.controlCenter, .notificationCenter)
  ' <<<"$data" >"$config.tmp"
  # On its own line, so that a failing jq above stops the migration
  mv "$config.tmp" "$config"
fi

# The bar in your own folder is a copy, which only a refresh brings up to date. It comes after shell.json,
# so the new bar reads the written layout. A failure must not leave this migration to run again.
"$SKEIN_PATH/libexec/skein-refresh-bar" ||
  echo "Warning: the bar was not refreshed. Run 'skein-exec skein-refresh-bar' from the desktop." >&2
