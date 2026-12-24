package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strings"
	"time"

	"skein-core/contract"
)

// known is every agent Skein can start. The id is also the name of its program.
// Until Skein's scripts use the Core, libexec/skein-default-agent has the same list.
var known = []struct{ id, name string }{
	{"claude", "Claude Code"},
	{"codex", "Codex"},
	{"opencode", "OpenCode"},
	{"agy", "Antigravity"},
	{"copilot", "GitHub Copilot"},
	{"crush", "Crush"},
	{"cursor-agent", "Cursor CLI"},
	{"grok", "Grok"},
	{"muse", "Muse Code"},
	{"omp", "Oh My Pi"},
	{"ori", "Ori"},
	{"pi", "Pi"},
}

// adapter is how the Core works with one agent. An agent without one is only listed.
type adapter struct {
	// probe finds out what the installed version can do.
	probe func(path string) (version string, can map[string]contract.Answer)
	// args start a conversation with a task, and with notes when there are any.
	args func(objective, notes string) []string
	// unattendedArgs do the same without a conversation.
	unattendedArgs func(objective, notes string) []string
	// report fills in the result from what the agent printed. It returns false when that is not a result.
	report func(output []byte, result *contract.Result) bool
}

var adapters = map[string]adapter{
	"claude": {probeClaude, claudeArgs, claudeUnattendedArgs, claudeReport},
}

func runAgents(args []string, stdout, stderr io.Writer) int {
	flags := flag.NewFlagSet("agents", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	asJSON := flags.Bool("json", false, "")
	if err := flags.Parse(args); err != nil || flags.NArg() > 0 {
		if errors.Is(err, flag.ErrHelp) {
			fmt.Fprint(stdout, usage)
			return 0
		}
		fmt.Fprint(stderr, usage)
		return exitUsage
	}

	agents := findAgents()
	if *asJSON {
		list := []json.RawMessage{}
		for _, agent := range agents {
			record, err := contract.Write(agent)
			if err != nil {
				fmt.Fprintln(stderr, "skein-core:", err)
				return 1
			}
			list = append(list, record)
		}
		out, _ := json.MarshalIndent(list, "", "  ")
		fmt.Fprintf(stdout, "%s\n", out)
		return 0
	}

	if len(agents) == 0 {
		fmt.Fprintln(stdout, "no agent found")
	}
	for _, agent := range agents {
		version := "version unknown"
		if agent.Version != nil {
			version = *agent.Version
		}
		fmt.Fprintf(stdout, "%s (%s), %s\n", agent.ID, agent.Name, version)
		if len(agent.Capabilities) == 0 {
			fmt.Fprintln(stdout, "  not checked: everything unknown")
			continue
		}
		var answers []string
		for _, name := range []string{contract.CanTask, contract.CanContext, contract.CanUnattended, contract.CanUsage} {
			answers = append(answers, name+" "+string(agent.Can(name)))
		}
		fmt.Fprintf(stdout, "  %s\n", strings.Join(answers, ", "))
	}
	return 0
}

// findAgents lists the agents in PATH.
func findAgents() []contract.Agent {
	agents := []contract.Agent{}
	for _, k := range known {
		if path, err := exec.LookPath(k.id); err == nil {
			agents = append(agents, describe(k.id, k.name, path))
		}
	}
	return agents
}

// describe asks the installed agent what it can do, when the Core knows how to ask.
func describe(id, name, path string) contract.Agent {
	agent := contract.Agent{SchemaVersion: contract.Version, ID: id, Name: name, Capabilities: map[string]contract.Answer{}}
	if a, ok := adapters[id]; ok && !downloads(path) {
		version, can := a.probe(path)
		if version != "" {
			agent.Version = &version
		}
		agent.Capabilities = can
	}
	return agent
}

// downloads reports whether the program is a script that fetches the agent when it is run, such as those
// that skein-npm-install writes. Asking one for its version would install something.
func downloads(path string) bool {
	file, err := os.Open(path)
	if err != nil {
		return false
	}
	defer file.Close()
	start, _ := io.ReadAll(io.LimitReader(file, 64<<10))
	return bytes.HasPrefix(start, []byte("#!")) &&
		(bytes.Contains(start, []byte("mise use")) || bytes.Contains(start, []byte("pnpm dlx")))
}

// askTimeout is a variable for the tests.
var askTimeout = 10 * time.Second

// ask runs a program with one option and returns what it prints, or nothing when it fails.
func ask(path, option string) string {
	ctx, cancel := context.WithTimeout(context.Background(), askTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, path, option)
	cmd.WaitDelay = time.Second // a child of the program may keep its output open
	cmd.Dir = os.TempDir()      // not the user's project, whose settings could play a part
	// mise's stand-ins for programs may install a missing version when they are run
	cmd.Env = append(os.Environ(), "MISE_AUTO_INSTALL=false", "MISE_EXEC_AUTO_INSTALL=false")
	out, err := cmd.Output()
	if err != nil {
		return ""
	}
	return string(out)
}
