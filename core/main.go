// Command skein-core works with coding agents for Skein, the same way on Linux and the Mac. It runs,
// answers and exits. README.md describes it.
package main

import (
	"fmt"
	"io"
	"os"
)

const exitUsage = 64

const usage = `usage: skein-core <command>

  agents       the agents on this machine, and what each can do
    --json     the answer for programs: a list of agent records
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
	case "help", "-h", "--help":
		fmt.Fprint(stdout, usage)
		return 0
	}
	fmt.Fprintf(stderr, "skein-core: no such command: %s\n%s", args[0], usage)
	return exitUsage
}
