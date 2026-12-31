#!/usr/bin/env bash

# The part of tests/check.sh that runs as a normal user with an empty home: turns Skein's AI integration
# on and off, and looks at what appears, what goes away and what stays.

set -eo pipefail
skein="$HOME/.local/share/skein"
settings="$HOME/.claude/settings.json"
export SKEIN_PATH="$skein"
export PATH="$HOME/agents:$PATH"
fail() { echo "  $*" >&2; exit 1; }
status_line() { jq -r '.statusLine.command' "$settings"; }
links() { find "$HOME" -type l -lname '*/default/agents/skills/*' | wc -l; }

command -v skein-core >/dev/null || fail "there is no skein-core to test with"
agents="$(skein-core agents --all --json | jq -r '.[].id' | sort)"
[[ -n $agents ]] || fail "skein-core knows no agent"
code=0
PATH=/usr/bin:/bin "$skein/libexec/skein-agent-core" agents >/dev/null 2>&1 || code=$?
[[ $code == 127 ]] || fail "without skein-core, skein-agent-core exits with $code"

# Agents that only say how they were started
mkdir -p "$HOME/agents"
for agent in $agents wl-copy; do
  printf '#!/bin/sh\necho "%s $*"\n' "$agent" >"$HOME/agents/$agent"
done
chmod +x "$HOME/agents"/*

# What someone has of their own
mkdir -p "$HOME/.claude/skills/diagnose-crash" "$HOME/.claude/skills/mine" "$HOME/.config/skein/defaults"
echo mine >"$HOME/.claude/skills/diagnose-crash/SKILL.md"
echo mine >"$HOME/.claude/skills/mine/SKILL.md"
echo claude >"$HOME/.config/skein/defaults/agent"

is_off() {
  [[ "$("$skein/libexec/skein-ai")" == off ]] || fail "AI is not off $1"
  [[ "$(links)" == 0 ]] || fail "skills are linked $1"
  "$skein/libexec/skein-agent" --inline 2>/dev/null && fail "an agent starts $1"
  "$skein/libexec/skein-agent" --inline --agent codex 2>/dev/null && fail "a named agent starts $1"
  "$skein/libexec/skein-default-agent" codex 2>/dev/null && fail "an agent can be chosen $1"
  [[ "$(status_line)" == my-status-line ]] || fail "Claude's status line is $(status_line) $1"
  [[ "$(<"$HOME/.config/skein/defaults/agent")" == claude ]] || fail "the default agent is forgotten $1"
  [[ "$(<"$HOME/.claude/skills/diagnose-crash/SKILL.md")" == mine && -f $HOME/.claude/skills/mine/SKILL.md ]] ||
    fail "skills of your own are changed $1"
}

is_off "on a new install"
(source "$skein/install/preflight/ai.sh") >/dev/null
is_off "after an installation nobody answers"

"$skein/libexec/skein-ai" on
[[ "$("$skein/libexec/skein-ai")" == on ]] || fail "AI does not turn on"
[[ "$(readlink "$HOME/.codex/skills/skein")" == "$skein/default/agents/skills/skein" ]] || fail "the skills are not linked"
[[ -f $HOME/.codex/skills/diagnose-crash/SKILL.md ]] || fail "the crash skill is not linked"
[[ -L $HOME/.claude/skills/diagnose-crash ]] && fail "a skill of your own is replaced"
[[ "$(status_line)" == my-status-line ]] || fail "turning AI on hooks into Claude"

# Every agent starts, with nothing but the question
for agent in $agents; do
  echo "$agent" >"$HOME/.config/skein/defaults/agent"
  "$skein/libexec/skein-agent" --inline --prompt "a question" >"$HOME/started" || fail "$agent does not start"
  grep -q "^$agent" "$HOME/started" || fail "$agent does not start"
  [[ $agent == crush ]] || grep -q "a question$" "$HOME/started" || fail "$agent does not get the question"
done
echo claude >"$HOME/.config/skein/defaults/agent"

# Every agent of the Core can be chosen, also by its other names, and choosing starts nothing
for name in $agents oh-my-pi:omp open-code:opencode openrouter:ori claude-code:claude antigravity:agy \
  antigravity-cli:agy gemini:agy gemini-cli:agy github-copilot:copilot muse-code:muse musecode:muse cursor:cursor-agent; do
  "$skein/libexec/skein-default-agent" "${name%:*}" >"$HOME/started" || fail "skein-default-agent does not take ${name%:*}"
  [[ "$(<"$HOME/.config/skein/defaults/agent")" == "${name#*:}" ]] || fail "${name%:*} does not choose ${name#*:}"
  [[ -z "$(<"$HOME/started")" ]] || fail "choosing ${name%:*} starts something: $(<"$HOME/started")"
done
"$skein/libexec/skein-default-agent" none || fail "the default agent cannot be cleared"
[[ -z "$("$skein/libexec/skein-default-agent")" ]] || fail "there is still a default agent after none"
echo claude >"$HOME/.config/skein/defaults/agent"

# An agent that is not there is neither chosen nor started
mv "$HOME/agents/grok" "$HOME/grok"
"$skein/libexec/skein-default-agent" grok 2>/dev/null && fail "an agent that is not there can be chosen"
[[ "$(<"$HOME/.config/skein/defaults/agent")" == claude ]] || fail "a failed choice changes the default"
"$skein/libexec/skein-agent" --inline --agent grok >/dev/null 2>&1 && fail "an agent that is not there starts"
mv "$HOME/grok" "$HOME/agents/grok"

# A named agent starts instead of the default, which stays
"$skein/libexec/skein-agent" --inline --agent codex --prompt "a question" >"$HOME/started" || fail "a named agent does not start"
[[ "$(<"$HOME/started")" == "codex -- a question" ]] || fail "instead of the named agent: $(<"$HOME/started")"
[[ "$(<"$HOME/.config/skein/defaults/agent")" == claude ]] || fail "starting a named agent changes the default"
for bad in "" "../claude" "claude;id" "Claude"; do
  "$skein/libexec/skein-agent" --inline --agent "$bad" >/dev/null 2>&1 && fail "--agent takes '$bad'"
done

# In a window of its own it gets the same question, which uwsm must not see: it writes what it starts to the journal
mkdir -p "$HOME/runtime"
printf '#!/bin/sh\necho "$*" >"$HOME/journal"\nls -l "$XDG_RUNTIME_DIR" >"$HOME/files"\nwhile [ "$1" != -e ]; do shift; done\nshift\nexec "$@"\n' >"$HOME/agents/uwsm-app"
chmod +x "$HOME/agents/uwsm-app"
question=$'--a "private"\nquestion'
XDG_RUNTIME_DIR="$HOME/runtime" "$skein/libexec/skein-agent-prompt" --no-notes "$question" >"$HOME/started" 2>/dev/null || fail "no agent starts in a window"
[[ "$(<"$HOME/started")" == "claude -- $question" ]] || fail "in a window the agent gets: $(<"$HOME/started")"
grep -q private "$HOME/journal" && fail "the question is in the journal"
grep -q '^-rw------- .*skein-prompt' "$HOME/files" || fail "others can read the question: $(<"$HOME/files")"
[[ -z "$(ls "$HOME/runtime")" ]] || fail "the file with the question stays"
XDG_RUNTIME_DIR="$HOME/runtime" "$skein/libexec/skein-agent" --agent codex >"$HOME/started" 2>/dev/null || fail "a named agent does not start in a window"
grep -q '^codex' "$HOME/started" || fail "in a window, instead of the named agent: $(<"$HOME/started")"

# Off takes the hook for Claude's limits away, and on brings it back for those who had it
"$skein/libexec/agents/skein-agents-setup" claude >/dev/null
"$skein/libexec/skein-ai" off
is_off "after turning it off"
"$skein/libexec/skein-ai" off
is_off "after turning it off twice"
"$skein/libexec/skein-ai" on
[[ "$(status_line)" == "$skein/libexec/agents/skein-claude-statusline" ]] || fail "Claude's limits are not read again"
(SKEIN_AI=off; source "$skein/install/preflight/ai.sh") >/dev/null
is_off "after an installation with SKEIN_AI=off"

# An update leaves it on for those who used it: they have a default agent, or Claude's limits
migrate() { # <on|off> <who>
  bash "$skein/migrations/1798097400.sh" >/dev/null || fail "the update fails for $2"
  [[ "$("$skein/libexec/skein-ai")" == "$1" ]] || fail "after an update AI is not $1 for $2"
  cmp -s "$skein/config/quickshell/skein/Skein.qml" "$HOME/.config/quickshell/skein/Skein.qml" || fail "the update does not bring the new shell"
}
migrate on "someone with a default agent"
"$skein/libexec/skein-ai" off
rm "$HOME/.config/skein/defaults/agent" "$HOME/.local/state/skein/toggles/ai-claude-limits"
migrate off "someone without an agent"
[[ "$(links)" == 0 ]] || fail "after an update with AI off the skills are still linked"
"$skein/libexec/agents/skein-agents-setup" claude >/dev/null
migrate on "someone with Claude's limits"
