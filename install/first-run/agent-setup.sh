#!/usr/bin/env bash

# Skein ships no default agent, so invite once rather than picking one for you.

"$SKEIN_PATH/libexec/skein-ai" is-on || exit 0
[[ -z $("$SKEIN_PATH/libexec/skein-default-agent") ]] || exit 0

(
  choice="$(notify-send --wait --urgency=critical --action="default=Choose" \
    "󰚩    Set your default agent" "Let your favorite agent help with Skein." 2>/dev/null)"
  [[ $choice == default ]] && qs -c skein ipc call settings page agents
) >/dev/null 2>&1 &
