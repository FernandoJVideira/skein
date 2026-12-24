# What a task costs

Measures five kinds of task with Claude Code alone and through `skein-core`: tokens, cost, time, and whether the result
was right. Later modes of the Core are compared with these numbers.

```bash
tests/usage/run.sh ~/usage plain edit feature investigation tutoring money
tests/usage/run.sh ~/usage core edit feature investigation tutoring money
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

- Each run gets a new copy of `shop`, a made-up project, and of `notes`, a made-up Brain. Yours are not touched.
- The agent does not see the checks. They are copied in when it is done, and run with the project's own tests.
- `investigation` and `tutoring` are wrong when a file was changed.
- Nobody answers questions during a run. The script starts Claude with `settings.json`, both ways alike, which lets it
  edit files in the copy and run `go`. The Core itself passes no permissions.
- When it is done, a run removes its copy and the transcript Claude kept of it, after copying that to the results.

**The answer to `investigation`:** `invoice.New` changes the order's own items, because `Lines` and `Items` share one
array. When saving fails and is tried again, the discount is taken off twice. Wrong are 1000, 1037, 1111 and 1148.
1074 was tried twice too, but has no discount, so it is right.

## The results

Each run has a folder with `result.json`, the answer, the changes, the output of the checks and the transcripts.
In `result.json`:

- `models` has the tokens of every model that worked on the task, subagents too. Cached tokens are separate.
- `cost_usd` is Claude Code's estimate from list prices, not what a subscription is charged.
- `first_request` has the tokens of the first request, and how many of them were cached: Claude's own prompt and tools,
  your settings, the task and the notes.
- `tools` counts what the agent used, and `limitations` names the tools it was refused.
- `seconds` includes starting the program and looking in the notes.
- A value that Claude did not report is `null`.

One run says little: the same task takes a different path each time. What one run puts in the cache is cheaper for the
next, so change which way goes first.
