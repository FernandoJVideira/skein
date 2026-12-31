// Command skein-core works with coding agents for Skein, the same way on Linux and the Mac. It runs,
// answers and exits. README.md describes it.
package main

import (
	"fmt"
	"io"
	"os"
)

const (
	exitPartial = 3
	exitUsage   = 64
)

const usage = `usage: skein-core <command>

  agents             the agents on this machine, and what each can do
    --json           the answer for programs: a list of agent records
    --all            also the known agents that are not installed

  default [<agent>|none]
                     print, choose or clear the default agent
  install <agent>    install an agent, with skein-ai on a Nix system and with mise elsewhere
  login <agent>      sign in to Claude Code or Codex with the agent's own command
  update <agent>     update an agent with whatever installed it
  remove <agent>     remove an agent with whatever installed it. Its login, settings and data stay

  usage [<agent>...]
                     tokens of the last 7 days and rate limits of Claude Code, Codex, OpenCode
                     and Gemini CLI, from their own files
    --json           the answer for programs: a list of agent-usage records

  clean              report what agents left of every project; changes nothing
    <project>        clean up one Brain project or folder: asks, backs up, and acts after a yes
    --undo [<id>]    put a cleanup back; without an id, list them
    --forget <id>    delete the backup of a cleanup

  start [<agent> [task]]
                     start an agent in this folder, with the notes that match the task.
                     Without a name, the default agent
  run <agent> <task>
                     do a task without a conversation, and print a result record as JSON.
                     Exits with 0 when the agent says that it finished, 3 when it was also
                     refused something, and 1 when it failed

  start and run take these options, before the agent:
    --project <id>   search the notes of this project instead of the folder's
    --no-notes       do not look in the notes
    --assist         give the agent a helper that only reads, or say that it works alone.
                     Needs a task
    --dry-run        show what would be started, as JSON, and start nothing
`

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

func run(args []string, stdout, stderr io.Writer) int {
	if len(args) == 0 {
		fmt.Fprint(stderr, usage)
		return exitUsage
	}
	switch args[0] {
	case "agents":
		return runAgents(args[1:], stdout, stderr)
	case "usage":
		return runUsage(args[1:], stdout, stderr)
	case "clean":
		return runClean(args[1:], stdout, stderr)
	case "start", "run":
		return runStart(args[0], args[1:], stdout, stderr)
	case "default", "install", "login", "update", "remove":
		return runManage(args[0], args[1:], stdout, stderr)
	case "help", "-h", "--help":
		fmt.Fprint(stdout, usage)
		return 0
	}
	fmt.Fprintf(stderr, "skein-core: no such command: %s\n%s", args[0], usage)
	return exitUsage
}
