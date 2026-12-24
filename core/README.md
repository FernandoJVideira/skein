# Skein AI Core

The part of Skein that works with coding agents and is the same on Linux and the Mac. It is becoming a program,
`skein-core`, that starts an agent with the notes it needs and then steps aside. So far it has the contracts only, and
nothing in Skein uses them yet.

It is written in Go with the standard library only. Run its checks with `tests/check.sh core`.

## The contracts

The records that the Core exchanges with agents and with Skein's interfaces are JSON. `contract/schemas/` defines them
as JSON Schemas, and `contract/testdata/` has an example of each.

| Record | What it says |
|---|---|
| `agent` | An agent program, and what it can do: `yes`, `no` or `unknown` |
| `task` | What the user asked for, where, and how to run it |
| `context` | The notes found for a task: at most five short extracts, each with its source and date |
| `result` | How an unattended task ended, in the agent's own words, and what it used |
| `usage` | Tokens, cost and time |

- **Unknown is said, not guessed.** In `usage`, `null` means that the agent did not report it. It never becomes zero. A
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
