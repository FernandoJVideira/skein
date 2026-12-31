# What a task costs

Measures six kinds of task in three ways: tokens, cost, time, and whether the result was right. The ways are Claude Code
alone (`plain`), through `skein-core` (`core`) and through `skein-core run --assist`, where Claude can start a helper
that only reads (`assisted`). Later modes of the Core are compared with these numbers.

```bash
tests/usage/run.sh ~/usage plain edit feature investigation tutoring money tickets
tests/usage/run.sh ~/usage core edit feature investigation tutoring money tickets
tests/usage/run.sh ~/usage assisted edit feature investigation tutoring money tickets
```

It uses the Claude account you are logged in with, your own Claude settings and the default model, so it counts towards
your limits. Nothing starts it but you. It needs `claude`, `skein-core`, `brain`, `go`, `jq` and `git`.

| Task | What it is | How it is judged |
|---|---|---|
| `edit` | change a default and its descriptions | `checks/edit` |
| `feature` | add a CSV export | `checks/feature` |
| `investigation` | find out why invoices are wrong, from the code and a long log | read the answer: see below |
| `tutoring` | explain a package, and give a hint for an exercise but not its code | read the answer |
| `money` | change prices to whole cents in every package | `checks/money` |
| `tickets` | read 40 support tickets and make the shop refuse the wrong orders they describe | `checks/tickets`, and the ticket numbers: see below |

- Each run gets a new copy of `shop`, a made-up project, and of `notes`, a made-up Brain. Yours are not touched.
- The agent does not see the checks. They are copied in when it is done, and run with the project's own tests.
- `investigation` and `tutoring` are wrong when a file was changed.
- Nobody answers questions during a run. The script starts Claude with `settings.json`, all ways alike, which lets it
  edit files in the copy, read the made-up notes and run `go`. The Core itself passes no permissions.
- When it is done, a run removes its copy and the transcript Claude kept of it, after copying that to the results.

**The answer to `investigation`:** `invoice.New` changes the order's own items, because `Lines` and `Items` share one
array. When saving fails and is tried again, the discount is taken off twice. Wrong are 1000, 1037, 1111 and 1148.
1074 was tried twice too, but has no discount, so it is right.

**The answer to `tickets`:** `prepare` makes the tickets in `support/` from `tickets/stories.txt`. Four kinds of order
were accepted and should have been refused:

| Kind | Tickets |
|---|---|
| a customer name of only white space | 2104, 2117, 2133 |
| a line break in the customer name | 2108, 2121, 2136 |
| the same item name twice in one order | 2102, 2115, 2129 |
| more than 500 of one item | 2106, 2119, 2131 |

2105, 2112, 2123, 2127 and 2134 look like another kind, but are fine or the customer's own mistake. The check leaves out
what the tickets do not settle, such as item names that differ only in case, or spaces around a name.

For `tickets`, `right` covers only the code. Compare the ticket numbers in `answer.md` with the table by hand.

## The results

Each run has a folder with `result.json`, the answer, the changes, the output of the checks and the transcripts.
In `result.json`:

- `models` has the tokens of every model that worked on the task, subagents too. Cached tokens are separate.
- `cost_usd` is Claude Code's estimate from list prices, not what a subscription is charged.
- `first_request` has the tokens of the first request, and how many of them were cached: Claude's own prompt and tools,
  your settings, the task and the notes.
- `tools` counts what the agent and its helpers used, and `limitations` names the tools it was refused. Helpers started
  are counted per kind, as `Agent:skein-helper` for the Core's own, and as `Agent` when no kind is named.
- `seconds` includes starting the program and looking in the notes.
- A value that Claude did not report is `null`.

## The baseline

One run of each on a Mac, in December 2026, with Claude Code 2.1.331 and Claude Opus 5.5.

| Task | Right, plain / Core | Cost, plain / Core | Seconds | Turns | Output tokens | First request, tokens |
|---|---|---|---|---|---|---|
| `edit` | yes / yes | $0.188 / $0.175 | 25 / 25 | 11 / 10 | 2,004 / 1,823 | 17,210 / 17,349 |
| `feature` | yes / yes | $0.456 / $0.381 | 84 / 73 | 19 / 15 | 9,924 / 7,883 | 17,470 / 17,929 |
| `investigation` | yes / yes | $0.242 / $0.271 | 40 / 45 | 8 / 9 | 3,262 / 4,005 | 17,275 / 17,644 |
| `tutoring` | yes / yes | $0.160 / $0.181 | 27 / 31 | 6 / 7 | 2,174 / 2,654 | 17,264 / 17,556 |
| `money` | yes / yes, see below | $0.751 / $0.893 | 166 / 202 | 27 / 33 | 18,520 / 21,529 | 17,570 / 18,025 |
| Together | | $1.796 / $1.901 | 342 / 376 | 71 / 74 | 35,884 / 37,894 | |

- The Core adds 139 to 459 tokens to the first request. About 7,750 tokens of it were cached both ways.
- The other differences may well be chance, with one run each. In an earlier pair of `edit`, the Core cost 34 % more
  ($0.183 / $0.245), with nothing cached in its first request.
- **`money` through the Core was judged wrong by its check, and that was the check's mistake.** The agent let
  `invoice.New` return an error too, which the task did not forbid, so the check did not compile. With that one call
  adapted, its work passes. The task now says that functions keep their parameters and results.
- In these runs Claude could not open the made-up notes in full. Now it can. So compare a new mode with new runs of
  both ways, not with this table alone.
- Four of the five runs through the Core ended as `partial`, though the work was right: Claude was refused a command
  and found another way.

One run says little: the same task takes a different path each time. What one run puts in the cache is cheaper for the
next, so change which way goes first.

## With a helper

December 2026, Claude Code 2.1.358 and Claude Opus 5.6. All six tasks ran in all three ways once, `plain` first, then
`core`, then `assisted`. The five tasks other than `tickets` ran side by side, so their seconds may be a little high.
`tickets` and `investigation` then ran twice more as `core`, and three times with the helper asked for. For that, one
sentence was added to the task by hand:

- `tickets`: "Let the skein-helper agent read the tickets, and work from its answer."
- `investigation`: "Let the skein-helper agent read the log, and work from its answer."

All 28 runs were right. The answers of `investigation`, `tutoring` and `tickets` were read.

| Task | Way | Right | Cost | Seconds | Refused | Helpers started |
|---|---|---|---|---|---|---|
| `edit` | plain | yes | $0.215 | 20 | Bash | 0 |
| `edit` | core | yes | $0.201 | 20 | Bash | 0 |
| `edit` | assisted | yes | $0.180 | 18 | Bash | 0 |
| `feature` | plain | yes | $0.608 | 101 | Bash, Write | 0 |
| `feature` | core | yes | $0.588 | 93 | Bash | 0 |
| `feature` | assisted | yes | $0.554 | 88 | Bash | 0 |
| `investigation` | plain | yes | $0.334 | 32 | Bash | 0 |
| `investigation` | core | yes | $0.346 | 22 | Bash | 0 |
| `investigation` | core | yes | $0.321 | 22 | Bash | 0 |
| `investigation` | core | yes | $0.319 | 24 | Bash | 0 |
| `investigation` | assisted | yes | $0.381 | 30 | Bash | 0 |
| `investigation` | assisted, asked for | yes | $0.385 | 52 | Bash | 1 |
| `investigation` | assisted, asked for | yes | $0.322 | 41 | Bash | 1 |
| `investigation` | assisted, asked for | yes | $0.335 | 47 | Bash | 1 |
| `tutoring` | plain | yes | $0.166 | 17 | Bash | 0 |
| `tutoring` | core | yes | $0.159 | 16 | Bash | 0 |
| `tutoring` | assisted | yes | $0.179 | 17 | Bash | 0 |
| `money` | plain | yes | $0.974 | 183 | Bash, Write | 0 |
| `money` | core | yes | $0.856 | 148 | Bash | 0 |
| `money` | assisted | yes | $0.860 | 149 | Bash | 0 |
| `tickets` | plain | yes | $1.164 | 51 | Bash | 0 |
| `tickets` | core | yes | $0.499 | 59 | Bash | 0 |
| `tickets` | core | yes | $0.508 | 58 | Bash | 0 |
| `tickets` | core | yes | $0.580 | 48 | Bash | 0 |
| `tickets` | assisted | yes | $0.588 | 57 | Bash | 0 |
| `tickets` | assisted, asked for | yes | $1.228 | 121 | Bash | 1 |
| `tickets` | assisted, asked for | yes | $1.101 | 114 | Bash | 1 |
| `tickets` | assisted, asked for | yes | $1.157 | 114 | Bash | 1 |

`core` next to the helper that was asked for, three runs each. Averages, with the lowest and highest. The context is
what the main agent's last request held: input, cache reads and cache writes.

| Task | Way | Cost | Seconds | Context at the end, tokens |
|---|---|---|---|---|
| `tickets` | core | $0.529 (0.499 to 0.581) | 55 (48 to 59) | 51,805 (46,863 to 60,076) |
| `tickets` | assisted, asked for | $1.162 (1.101 to 1.229) | 116 (114 to 121) | 32,610 (29,576 to 35,531) |
| `investigation` | core | $0.329 (0.319 to 0.346) | 23 (22 to 24) | 40,443 (38,650 to 43,093) |
| `investigation` | assisted, asked for | $0.347 (0.322 to 0.386) | 47 (41 to 52) | 27,715 (26,497 to 29,097) |

What it means, and what it does not:

- **Claude never started the helper by itself:** in none of the six tasks, and not in the
  [`helper` scenario](../scenarios/README.md) either. The runs use your own Claude settings and instructions, which here
  ask for direct work. That may be a reason. It was not tested.
- **Asked for, the helper took about twice as long** and was as right. It cost about 2.2 times as much for `tickets`
  and about the same for `investigation`.
- **The main agent's context ended about a third smaller.** Whether that helps in a long conversation was not measured.
- One likely reason for the cost of `tickets`: the helper has no shell and read the tickets in full, while the `core`
  runs mostly filtered them with `grep`.
- `plain` has one run per task and always went first, so small differences between `plain` and `core` mean nothing.
- Working in parallel was not measured.
- The usage of a helper is counted: in one run of `helper-permissions`, the Opus tokens of the main agent and the helper
  in the transcripts add up to exactly the reported ones.
