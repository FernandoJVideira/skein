#!/usr/bin/env bash
# A fresh home starts at the installed version. Never mark later migrations
# on an existing installation, including one with a skipped migration.
set -euo pipefail
state="$HOME/.local/state/skein"
[[ ! -e "$state/migrations" ]] || exit 0
root="$(cd -- "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
mkdir -p "$state"
tmp=$(mktemp -d "$state/.migrations.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
for file in "$root"/migrations/*.sh; do
  [[ -f $file ]] || continue
  touch "$tmp/${file##*/}"
done
mv -T "$tmp" "$state/migrations"
