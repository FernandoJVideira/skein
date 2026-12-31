# Skein AI Core

The part of Skein that works with coding agents and is the same on Linux and the Mac: a program, `skein-core`, that
starts an agent with the notes it needs and then steps aside. Skein's own scripts start every agent through it.

It is written in Go with the standard library only. Run its checks with `tests/check.sh core`.

## Starting an agent

```bash
skein-core start claude "Why is the invoice export a spreadsheet?"
```

One agent does the work. No other agent plans it or decides whether it is simple. `start` works in the current folder:

1. It asks the installed agent what it can do, and says so when that is not enough.
2. It runs `brain find` once with the task. The [Brain](https://github.com/FernandoJVideira/dotfiles/blob/master/docs/brain.md)
   is the user's vault of notes. Without the command, the vault or a usable answer within five seconds, the agent starts
   without notes.
3. It becomes the agent. Nothing of the Core keeps running, so it sees no result and no usage.

- **The agent gets short extracts, never whole notes:** at most five, each with its path, line, date and status. A note
  that shares only one word with a task of three words or more is left out.
- **The agent is told that the search was done,** so that it does not repeat it. `brain` compares words, and a task is often
  worded differently from the note. So when nothing matched, the agent may search once more with better words.
- **Without a task nothing is looked up.** The agent does that itself once it has one.
- **The Core adds no option that changes what the agent asks before it acts.**
- Claude Code gets the notes apart from the task. Codex gets them after the task, in the same prompt, because its only
  other way is deprecated and would replace your own `developer_instructions`.
- The task and the extracts are part of the agent's command line, which other users of the machine may be able to see.

Without a name, `start` starts the default agent.

`--project <id>` searches another project's notes, `--no-notes` does not look, and `--dry-run` prints the task, the notes
and the command as JSON and starts nothing.

| Agent | With a task | With notes | Without a conversation |
|---|---|---|---|
| Claude Code | yes | yes | yes |
| Codex | yes | yes | yes |
| OpenCode, Antigravity, Copilot, Cursor CLI, Grok, Muse Code, Oh My Pi, Ori, Pi | yes | no | no |
| Crush | no: it only takes one in a mode that approves everything itself | no | no |

On Linux, `libexec/skein-agent` starts the default agent, or the one named with `--agent`, this way. It gives the task to
the agent's window in a file that only the user can read, because uwsm writes every command it starts to the journal.
The questions that Skein writes itself, about a crash or a system report, are asked with `--no-notes`: their words match
notes about something else.

## A task without a conversation

```bash
skein-core run claude "List the tests that have no assertion"
```

`run` looks up notes in the same way, waits for the agent and prints a `result` record, with the agent's answer in
`summary`. It takes the same options as `start`.

- **The exit code is 0 for `succeeded`, 3 for `partial` and 1 for anything else.** The agent said that it finished; the
  Core did not check the work.
- **Nobody is there to answer.** The Core leaves the agent's permission settings alone, so what the agent would ask about is
  refused. The result is then `partial` and names the tool, not what it was asked to do. The work may still be right,
  because the agent often finds another way. A script that gets a 3 has to look at the work itself, or show the answer.
- **For Claude Code, `usage` counts every model that worked on the task,** also those of subagents. The cost is worked out
  from list prices. Calls that Claude Code had to repeat are counted too.
- **Codex reports no model name and no cost,** and its count leaves out the agents it started. The result says so when
  it started one. An answer that was cut off and asked for again may be missing from the count, and the result says
  so.
- **For Codex, the result says that something was refused, but not what.** A command that Codex's sandbox stopped looks
  like any other failed command, so `succeeded` does not rule that out.
- **Codex refuses to work in a folder that is neither trusted nor in a Git repository.** The Core does not switch that off.
- **Stopping it** (Ctrl-C) stops the agent and gives a result that says `cancelled`.

## With a helper

```bash
skein-core run --assist claude "Which of these logs shows the first failure?"
```

`--assist` gives the agent a helper, `skein-helper`, for a side job with much to read and little to report back. `start`
and `run` take it, only with a task. It is not the default, and the agent decides whether to use the helper.

- **The helper only reads.** It has the tools `Read`, `Grep` and `Glob`, so it cannot start others.
- **Claude's own permission rules are what limit it.** The Core names no model and no permission mode for it.
- **Only Claude Code can have one,** of the tested version or a later patch, when its help lists `--agents`. Other agents
  work alone and say so. A `result` then has that in `limitations`, and its status does not change.
- The task record says `assisted` in `mode` when the helper was given, and `direct` otherwise.
- **The task has to ask for the helper.** In the measurements, Claude did not start it by itself.
- **Asked for, it took about twice as long** and cost the same to 2.2 times as much, with results as right. See
  [the measurements](../tests/usage/README.md#with-a-helper).
- **The Core does not run several agents at once or coordinate them.** That is not built, because in the measurements
  one helper cost as much or more and took longer.

## Choosing, installing, signing in, updating and removing

```bash
skein-core default [<agent>|none]   # print, choose or clear the default agent
skein-core install <agent>
skein-core login <agent>            # Claude Code and Codex
skein-core update <agent>
skein-core remove <agent>
```

The default is one line in `~/.config/skein/defaults/agent`. Choosing an agent starts nothing, and none is chosen for you.

`install` does nothing when the agent is already there. Otherwise it calls `skein-ai install` on a system with
`/etc/skein/selection` (a Nix system), and `mise use -g` elsewhere. Only whoever installed an agent updates or removes
it. That is `managed_by` in the agent record, worked out from the program's real path:

| `managed_by` | Recognised by | `update` | `remove` |
|---|---|---|---|
| `nix` | in `/nix/store` | `skein-ai update`, all of them together. Without `/etc/skein/selection`, explained only | `skein-ai remove`, under the same condition |
| `mise` | mise's shim or install folder | `mise upgrade` | `mise unuse -g` |
| `homebrew` | in a `Cellar` or `Caskroom` | `brew upgrade` | `brew uninstall` |
| `self` | elsewhere in your home folder, or put into a runtime of mise's (`npm install -g` and the like) | `claude update` or `codex update`; others are explained | explained only |
| `script` | a script that downloads the agent at each start | nothing to do | explained only |
| `unknown` | anything else, such as `/usr/bin` | explained only | explained only |

`login` runs the agent's own sign-in command in this terminal, `claude auth login` or `codex login`, and returns its
exit code. Skein never reads, keeps, prints or logs a password, key or token, or the account's name or email. The name of
the plan is the one thing it reads about an account: [`usage`](#usage-and-limits) shows it. The agent keeps its login itself:

- **Claude Code:** in the Keychain on macOS, and in a file that only you can read on Linux.
- **Codex:** in such a file on both, or in the system's keyring when you set `cli_auth_credentials_store = "keyring"` in
  Codex's own `config.toml`, which Skein does not change.

`agents` says `signed in` or `not signed in` for these two, and `--json` has it as `signed_in`: `yes`, `no` or
`unknown`. The answer comes from `claude auth status` and `codex login status`. **`not signed in` is only about the
agent's own login:** Codex with a local model, or Claude Code with another provider, may work without it. It blocks
nothing.

`remove` asks first (`skein-ai` asks by itself) and keeps logins, settings and data. It fails when the agent is still
found afterwards. A removed default agent leaves no default.

## Cleaning up projects

```bash
skein-core clean                   # a report on every project; changes nothing
skein-core clean <project>         # a Brain id or a folder: asks, shows the plan, and acts after a yes
skein-core clean --undo [<id>]     # put a cleanup back; without an id, list them
skein-core clean --forget <id>     # delete its backup, after asking
```

The report shows each project's folders, Claude Code sessions, last commit, Brain status and where it is registered, with
a recommendation that changes nothing by itself. Folders are joined into a project by what `brain project` says, or else
by where Claude's memory link leads. Of transcripts it reads only dates, sizes and the folder they were made in.

For one project it asks two separate things, about the Brain's records and about Claude's history, and an empty answer
keeps. The Brain changes its records itself (`brain lifecycle`), and Claude deletes its history itself (`claude purge`,
which also asks). Repositories and working folders are not touched.

- **It stops and changes nothing** without a terminal, while a Claude session runs in one of the folders, when
  `claude purge --dry-run` prints anything that is not understood, with another Claude Code series than the tested one
  (`purgeTested` in `clean_claude.go`), when you keep a memory that the purge would delete, and when
  `CLAUDE_CONFIG_DIR` is set.
- **A session that starts while `claude purge` asks its own question is not noticed.** Do not start one then.
- **The backup is made first,** in `~/.local/state/skein/clean/<id>/` (or under `XDG_STATE_HOME`). Transcripts are hard
  links where possible, so it takes little time and space. Of `~/.claude.json` and the prompt history it keeps only the
  project's own entry and lines. The entry can hold MCP settings, so only you can read it.
- **`--undo` puts back only what is missing** and says what it left alone. It needs every Claude session to be closed,
  because Claude writes the same files.
- **Without `brain` or a vault,** only what is Claude's own can be cleaned up: its history, and memory that it keeps in a
  folder of its own.

## What each agent can do

`skein-core agents` lists the agents in `PATH` and what each can do. A mise shim that would run nothing does not count:
the next program in `PATH` does. `--json` gives `agent` records. It sends no prompt,
so it costs nothing. `--all` also lists the known agents that are not there. Settings > Agents takes its list from
`skein-core agents --all --json`.

| `installed` | Means |
|---|---|
| `yes` | the program is in `PATH` |
| `no` | it is not in `PATH` (only listed with `--all`) |
| `unknown` | `PATH` has only a script that downloads the agent when it is run |

| Capability | The agent can |
|---|---|
| `task` | start a conversation with a task |
| `context` | get the Core's notes with the task |
| `unattended` | do a task without a conversation and report the end as JSON |
| `usage` | say in that report what it used |
| `subagents` | get a helper from the Core that only reads, and count what it used |

- **`yes`** needs evidence from the installed version: its own `--help` lists the options that the Core needs.
- **`unknown`** is everything else. An option that the help does not mention may only be undocumented, so that is not a
  `no`. A `no` is for something that was tried and failed.
- **Agents that the Core does not know how to ask are listed, never run.** Some commands in `~/.local/bin` install the
  agent when they are run, even for `--version`. The Core recognises those scripts and does not run them for any agent.

| Agent | Tried by hand | Seen |
|---|---|---|
| Claude Code | 2.1.331 | One unattended task: a JSON result with tokens and cost, and it followed the added context. One conversation started with a task and notes. A subagent's tokens were in the usage |
| Codex | 0.180.0 | One unattended task whose file change and command were refused: JSON events with tokens, and a `partial` result. One question that it answered from the added notes, with its tokens. Outside a Git repository it refused to work |

The help does not tell that an agent's JSON reports usage. `usage` is therefore `yes` only for the version in the table
and later patches of it (`claudeTested` in `claude.go`, `codexTested` in `codex.go`). `subagents` is tied to it too.
After trying a newer series, change both the table and that value.

## Usage and limits

```bash
skein-core usage                 # every agent that left files on this machine
skein-core usage --json claude   # agent-usage records, for programs
```

It shows the tokens of today and the 6 days before, by day and by model, and how much of each rate limit is used. The bar's
agents panel, Settings > Agents and the control centre take their numbers from it. It asks no service and starts no agent:
it reads the files that the agents keep themselves, and of those only the ones that changed in these days.

| Agent | Tokens from | Limits from |
|---|---|---|
| Claude Code | `~/.claude/projects` | what its status line reports, once `skein-agents-setup claude` has set that up |
| Codex | `~/.codex/sessions` | the same files |
| OpenCode | its database, with the `sqlite3` program, and the message files of older versions | not reported |
| Gemini CLI | `~/.gemini/tmp` | not reported |

- **The tokens include those read from and written to the cache,** which are most of them and cost less. So the number is not a
  measure of cost.
- **Unknown is not zero.** When files cannot be read, `days` and `models` are `null` and `usage_unknown` says why. When there
  are no limits, `limits_unknown` says why. The reasons are fixed words, never an error's text.
- **Conversations stay where they are.** The logs hold them, but only dates, model names and counts are taken out.
- **The plan's name** comes from three fields of `~/.claude.json`. Nothing else about the account is taken from it.
- **A limit is as old as the agent's last message.** One whose window has ended since is left out.

## Building it

It is part of Skein's AI integration, so it is built only with that on: by the installer, by `skein-update` and when AI is
turned on. `libexec/skein-core-build` builds it into `bin/`, with the Go on the machine or one that mise downloads. A
package of Skein brings its own: `package.nix` is the one for Nix.

What a task costs through the Core, next to Claude Code alone, is measured with `tests/usage/run.sh`. See
[its README](../tests/usage/README.md). `tests/scenarios/run.sh` checks how whole tasks go with the real Claude Code:
[its README](../tests/scenarios/README.md).

## The contracts

The records that the Core exchanges with agents and with Skein's interfaces are JSON. `contract/schemas/` defines them
as JSON Schemas, and `contract/testdata/` has an example of each.

| Record | What it says |
|---|---|
| `agent` | An agent program, and what it can do: `yes`, `no` or `unknown` |
| `task` | What the user asked for, where, and how to run it |
| `context` | The notes found for a task: at most five short extracts, each with its source and date |
| `result` | How an unattended task ended, in the agent's own words, and what it used |
| `usage` | Tokens, cost and time of one task |
| `agent-usage` | What one agent used in the last 7 days over every task, and how far its limits are |

- **Unknown is said, not guessed.** In `usage` and `agent-usage`, `null` means not known. It never becomes zero. A
  capability that is not listed counts as `unknown`.
- **A claim is not a fact.** `summary` is what the agent says it did. Nobody checked it. Each entry of
  `checks` says whether the agent claims it or the Core saw it.
- **None is not the same as not reported.** In `result`, an empty `changed_files` or `checks` means that there were none. When
  nobody reported them, the field is left out.
- **A conversation has no result.** The agent takes the Core's place, so the Core is not there when it ends.
- **Versions.** Every record has a `schema_version`. It changes when a field is removed or changes its meaning. New
  optional fields do not change it, and readers ignore fields they do not know. A record of another version is refused.
- **Errors name the field, not its value,** which may be private.

To change a contract, change its schema and the type in `contract/contract.go`. A test fails when the two differ.
`contract/schema.go` knows only the parts of JSON Schema used here and refuses a schema that uses another.
