#!/usr/bin/env bash

# Measures what a task costs with Claude Code alone and through skein-core. README.md explains it.
#
#   tests/usage/run.sh <results folder> <plain|core|assisted> <task>...
#   tests/usage/run.sh --prepare <empty folder> <task>    only make the project, to look at it
#
# This uses the Claude account you are logged in with.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() { echo "run.sh: $*" >&2; exit 2; }

# A month of the shop's log. The same every time.
shop_log() {
  awk 'BEGIN {
    seed = 7
    for (i = 0; i < 6000; i++) {
      at = sprintf("2026-11-%02dT%02d:%02d:%02dZ", 1 + int(i / 200), int(i % 200 * 24 / 200), i * 7 % 60, i * 13 % 60)
      seed = (seed * 25173 + 13849) % 65536 # not rand(), which every awk does differently
      noise = int(seed / 256) % 40
      if (noise == 0) print at, "WARN slow write took=" 300 + seed % 900 "ms"
      else if (noise == 1) print at, "WARN customer has no address, using the last one"
      else if (noise == 2) print at, "ERROR mail not sent, will be sent with the next batch"
      else print at, "INFO health check ok in " 1 + seed % 9 "ms"
      if (i == 2900) print at, "INFO updated to version 1.8.2: totals are rounded to two decimals"
      if (i % 40) continue
      number = 1000 + i / 40
      subtotal = 20 + number * 7 % 180
      discount = number % 3 * 5
      off = 1 - discount / 100
      printf "%s INFO order saved id=%d subtotal=%.2f\n", at, number, subtotal
      tries = number % 37 == 1 ? 2 : 1
      if (tries == 2) printf "%s WARN invoice not saved number=%d attempt=1 error=\"disk busy\"\n", at, number
      printf "%s INFO invoice saved number=%d attempt=%d discount=%d total=%.2f\n", at, number, tries, discount, subtotal * off ^ tries
    }
  }'
}

# The shop's support tickets: the conversations in tickets/stories.txt, with output pasted in. The same every time.
support_tickets() { # <folder>
  mkdir "$1"
  awk -v dir="$1" '
    function roll(n) { seed = (seed * 25173 + 13849) % 65536; return int(seed / 256) % n }
    function put(text) { print text > file }
    function stamp(i) { return sprintf("%sT%02d:%02d:%02dZ", day, 8 + int(i / 4), i * 17 % 60, roll(60)) }
    BEGIN { split("Ann Baker,Bo Lind,Carla Nunes,Deniz Kaya,Emil Novak,Fatima Haddad,Greta Olsen,Hugo Martins,Iris Weber,Jonas Berg,Kenji Sato,Lucia Romano", who, ",") }
    /^@ticket / {
      if (file) close(file)
      file = dir "/ticket-" $2 ".md"
      day = $3
      seed = $2
      title = $0
      sub(/^@ticket [0-9]+ [0-9-]+ /, "", title)
      put("# Ticket " $2 ": " title "\n\nOpened " day "\n")
      next
    }
    /^@log$/ {
      put("\n```\n$ tail -n 30 logs/shop.log")
      for (i = 0; i < 30; i++) {
        kind = roll(12)
        if (kind == 0) put(stamp(i) " WARN slow write took=" 300 + roll(250) "ms")
        else if (kind == 1) put(stamp(i) " ERROR mail not sent, will be sent with the next batch")
        else if (kind < 5) put(sprintf("%s INFO order saved id=%d subtotal=%d.%02d", stamp(i), 6000 + roll(250), 5 + roll(200), roll(100)))
        else if (kind < 7) put(sprintf("%s INFO invoice saved number=%d attempt=1 discount=0 total=%d.%02d", stamp(i), 6000 + roll(250), 5 + roll(200), roll(100)))
        else put(stamp(i) " INFO health check ok in " 1 + roll(9) "ms")
      }
      put("```\n")
      next
    }
    /^@list$/ {
      put("\n```\n$ shop invoice list")
      number = 6000 + roll(200)
      for (i = 0; i < 66; i++) {
        number += 1 + roll(3)
        put(sprintf("%d  %s  %d.%02d", number, who[1 + roll(12)], 4 + roll(250), 5 * roll(20)))
      }
      put("```\n")
      next
    }
    /^@ls$/ {
      put("\n```\n$ ls -l data/orders | tail -n 30")
      number = 6000 + roll(200)
      for (i = 0; i < 30; i++) {
        number += 1 + roll(3)
        put(sprintf("-rw-r--r--  1 shop  staff  %d %s %02d:%02d %d.json", 120 + roll(200), day, 8 + int(i / 4), i * 17 % 60, number))
      }
      put("```\n")
      next
    }
    { put($0) }
  ' "$here/tickets/stories.txt"
}

prepare() { # <folder> <task>: makes <folder>/shop and <folder>/notes
  mkdir -p "$1"
  cp -R "$here/shop" "$1/shop"
  cp -R "$here/notes" "$1/notes"
  if [[ $2 == investigation ]]; then
    cp -R "$here/investigation/." "$1/shop/"
    mkdir "$1/shop/logs"
    shop_log >"$1/shop/logs/shop.log"
  fi
  [[ $2 != tickets ]] || support_tickets "$1/shop/support"
  git -C "$1/shop" init -q
  git -C "$1/shop" add -A
  git -C "$1/shop" -c user.name=baseline -c user.email=baseline@example.com -c commit.gpgsign=false commit -qm start
}

# yes or no when a program can tell, and otherwise what a person has to look at
judge() { # <folder> <task>
  if [[ -d $here/checks/$2 ]]; then
    cp "$here/checks/$2/check_test.go" "$1/shop/check_test.go"
    if (cd "$1/shop" && go vet ./... && go test -count=1 ./...) >"$1/check.txt" 2>&1; then echo yes; else echo no; fi
    rm "$1/shop/check_test.go"
  elif [[ -n $(git -C "$1/shop" status --porcelain) ]]; then
    echo no
  else
    echo "read the answer"
  fi
}

measure() { # <results folder> <plain|core|assisted> <task>
  local work out="$1/$3-$2" objective begin took code=0 transcripts file name
  [[ ! -e $out ]] || die "$out is there already"
  mkdir -p "$out"
  work="$(cd "$(mktemp -d)" && pwd -P)"
  prepare "$work/run" "$3"
  objective="$(<"$here/tasks/$3.md")"
  # Claude does not believe what a new folder says about permissions. So this script gives them, for all ways alike:
  # skein-core has no option for it, and should not. The notes are outside the project, so they are named too.
  mkdir "$work/bin"
  printf '#!/usr/bin/env bash\nexec %q --add-dir %q --settings %q "$@"\n' \
    "$(command -v claude)" "$work/run/notes" "$here/settings.json" >"$work/bin/claude"
  chmod +x "$work/bin/claude"
  begin="$(date +%s)"
  (
    cd "$work/run/shop"
    export BRAIN_DIR="$work/run/notes" PATH="$work/bin:$PATH"
    case $2 in
    plain) claude --print --output-format json -- "$objective" ;;
    core) skein-core run claude "$objective" ;;
    assisted) skein-core run --assist claude "$objective" ;;
    esac
  ) </dev/null >"$out/output.json" 2>"$out/messages.txt" || code=$?
  took=$(($(date +%s) - begin))

  git -C "$work/run/shop" add -AN
  git -C "$work/run/shop" diff >"$out/changes.diff"
  # Claude keeps what it did in a folder named after the project's
  transcripts="$work/run/shop"
  transcripts="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/${transcripts//[^a-zA-Z0-9]/-}"
  mkdir "$out/transcripts"
  # A helper's transcript is in a folder below its session's. The path goes into the name, so that none overwrites another.
  while IFS= read -r file; do
    name="${file#"$transcripts"/}"
    cp "$file" "$out/transcripts/${name//\//-}"
  done < <(find "$transcripts" -name '*.jsonl' 2>/dev/null)
  jq -r '.summary // .result // empty' "$out/output.json" >"$out/answer.md" || true

  find "$out/transcripts" -name '*.jsonl' -exec cat {} + | jq -s '
    map(select(.type == "assistant" and .message.usage)) as $said
    | { tools: ([$said[].message.content[]? | select(.type == "tool_use")] | unique_by(.id)
          | map(if .name == "Agent" and .input.subagent_type then .name += ":" + .input.subagent_type else . end) | group_by(.name)
          | map({key: .[0].name, value: length}) | from_entries),
        first_request: ([$said[] | select(.isSidechain != true)] | first | .message.usage // null
          | if . then { tokens: (.input_tokens + .cache_read_input_tokens + .cache_creation_input_tokens),
              cached: .cache_read_input_tokens } else null end) }' >"$out/work.json"
  jq -n --arg task "$3" --arg way "$2" --arg right "$(judge "$work/run" "$3")" --argjson code "$code" --argjson took "$took" \
    --arg version "$(claude --version | cut -d' ' -f1)" --slurpfile output "$out/output.json" --slurpfile work "$out/work.json" '
    ($output[0] // {}) as $o
    | (if $way != "plain" then
        { status: $o.status, models: $o.usage.models, cost_usd: $o.usage.cost_usd, turns: $o.usage.turns, limitations: $o.limitations }
      else
        { status: (if $o.is_error == false then "succeeded" else "failed" end),
          models: (if $o.modelUsage then [$o.modelUsage | to_entries[] | { model: .key, input_tokens: .value.inputTokens,
            output_tokens: .value.outputTokens, cache_read_tokens: .value.cacheReadInputTokens,
            cache_write_tokens: .value.cacheCreationInputTokens }] else null end),
          cost_usd: $o.total_cost_usd, turns: $o.num_turns,
          limitations: [$o.permission_denials[]? | "not allowed: " + .tool_name] | unique }
      end) as $r
    | { task: $task, way: $way, right: $right, exit: $code, seconds: $took, claude: $version } + $r + $work[0]' >"$out/result.json"
  [[ -f $work/run/check.txt ]] && cp "$work/run/check.txt" "$out/"
  # Only what this run made
  rm -rf "$work" "$transcripts"
  jq -c 'del(.models)' "$out/result.json"
}

if [[ ${1:-} == --prepare ]]; then
  [[ $# == 3 && -f $here/tasks/$3.md ]] || die "use: --prepare <empty folder> <task>"
  [[ ! -e $2/shop ]] || die "$2 is not empty"
  prepare "$2" "$3"
  exit
fi
[[ $# -ge 3 && $2 =~ ^(plain|core|assisted)$ ]] || die "use: <results folder> <plain|core|assisted> <task>..."
for tool in claude skein-core brain go jq git; do
  command -v "$tool" >/dev/null || die "$tool is not installed"
done
results="$1" way="$2"
shift 2
for task in "$@"; do [[ -f $here/tasks/$task.md ]] || die "no such task: $task"; done
mkdir -p "$results"
results="$(cd "$results" && pwd)"
for task in "$@"; do measure "$results" "$way" "$task"; done
