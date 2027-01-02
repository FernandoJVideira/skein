#!/usr/bin/env bash
set -euo pipefail

# The timers and the crash watcher were skipped at login: systemd asked for the desktop before the session
# had named it. A masked unit is a link, so it stays masked.
units=(skein-battery-monitor.timer skein-update-check.timer skein-weather-check.timer skein-crash-watch.service)

for unit in "${units[@]}"; do
  file="$HOME/.config/systemd/user/$unit"
  if [[ -f $file && ! -L $file ]]; then
    skein-refresh-config "systemd/user/$unit"
  fi
done

systemctl --user daemon-reload || true
# One by one: a unit that is masked or not installed must not keep the others from starting
for unit in "${units[@]}"; do
  systemctl --user start "$unit" 2>/dev/null || true
done
