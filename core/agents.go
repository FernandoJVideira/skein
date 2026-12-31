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
	"slices"
	"strings"
	"time"

	"skein-core/contract"
)

// known is every agent Skein can start. The id is also the name of its program.
// libexec/skein-default-agent, which chooses them on Linux, takes each of them.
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

// adapter is how the Core works with one agent. What is nil is not supported for that agent.
type adapter struct {
	// probe finds out what the installed version can do.
	probe func(path string) (version string, can map[string]contract.Answer)
	// always is what a conversation needs, with a task or without.
	always []string
	// args start a conversation with a task, and with notes when the agent was found to take them.
	args func(objective, notes string) []string
	// unattendedArgs do the same without a conversation.
	unattendedArgs func(objective, notes string) []string
	// helper are the arguments that give the agent a helper that only reads.
	helper []string
	// report fills in the result from what the agent printed. It returns false when that is not a result.
	report func(output []byte, result *contract.Result) bool
	// signedIn asks the agent whether it has a login of its own. It never passes on whose.
	signedIn func(path string) contract.Answer
	// login are the arguments that make the agent's program sign in.
	login []string
}

// No option here may skip or loosen an agent's questions before it acts: a task can carry text from a crash
// or a log. Anyone who wants fewer questions sets that in the agent's own settings.
var adapters = map[string]adapter{
	"claude": {probe: probeClaude, args: claudeArgs, unattendedArgs: claudeUnattendedArgs, report: claudeReport,
		signedIn: claudeSignedIn, login: []string{"auth", "login"}, helper: []string{"--agents", claudeHelper}},
	"codex": {probe: probeCodex, args: codexArgs, unattendedArgs: codexUnattendedArgs, report: codexReport,
		signedIn: codexSignedIn, login: []string{"login"}},
	"opencode":     {args: taskAfter("--prompt")},
	"agy":          {args: taskAfter("--prompt-interactive")},
	"copilot":      {args: taskAfter("--interactive")},
	"crush":        {}, // takes a task only in `crush run`, which approves everything itself
	"cursor-agent": {args: taskAfter("agent", "--")},
	"grok":         {args: taskAfter("--")},
	"muse":         {args: taskAfter("--")},
	"omp":          {args: taskAfter("--")},
	"ori":          {always: []string{"code"}, args: taskAfter("--interactive", "--prompt")},
	"pi":           {args: piArgs},
}

func taskAfter(options ...string) func(objective, notes string) []string {
	return func(objective, _ string) []string { return append(slices.Clone(options), objective) }
}

// piArgs keeps a task that starts with a dash from being read as an option. Pi has no "--" for that.
func piArgs(objective, _ string) []string {
	if strings.HasPrefix(objective, "-") {
		objective = " " + objective
	}
	return []string{objective}
}

func runAgents(args []string, stdout, stderr io.Writer) int {
	flags := flag.NewFlagSet("agents", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	asJSON := flags.Bool("json", false, "")
	all := flags.Bool("all", false, "")
	if err := flags.Parse(args); err != nil || flags.NArg() > 0 {
		if errors.Is(err, flag.ErrHelp) {
			fmt.Fprint(stdout, usage)
			return 0
		}
		fmt.Fprint(stderr, usage)
		return exitUsage
	}

	agents := findAgents(*all)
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
		if agent.Installed == contract.No {
			fmt.Fprintf(stdout, "%s (%s), not installed\n", agent.ID, agent.Name)
			continue
		}
		version := "version unknown"
		if agent.Version != nil {
			version = *agent.Version
		}
		signedIn := map[contract.Answer]string{contract.Yes: ", signed in", contract.No: ", not signed in"}[agent.SignedIn]
		fmt.Fprintf(stdout, "%s (%s), %s, managed by %s%s\n", agent.ID, agent.Name, version, agent.ManagedBy, signedIn)
		if len(agent.Capabilities) == 0 {
			fmt.Fprintln(stdout, "  not checked: everything unknown")
			continue
		}
		var answers []string
		for _, name := range []string{contract.CanTask, contract.CanContext, contract.CanUnattended, contract.CanUsage, contract.CanSubagents} {
			answers = append(answers, name+" "+string(agent.Can(name)))
		}
		fmt.Fprintf(stdout, "  %s\n", strings.Join(answers, ", "))
	}
	return 0
}

// findAgents lists the agents in PATH, and with all also the known ones that are not there.
func findAgents(all bool) []contract.Agent {
	agents := []contract.Agent{}
	for _, k := range known {
		if path, found := findProgram(k.id); found {
			agent := describe(k.id, k.name, path)
			// Not in describe, which start and run use too: a login is nothing they wait for.
			// Installed is unknown for a script that downloads the agent, which must not be run.
			if signedIn := adapters[k.id].signedIn; signedIn != nil && agent.Installed == contract.Yes {
				agent.SignedIn = signedIn(path)
			}
			agents = append(agents, agent)
		} else if all {
			agents = append(agents, contract.Agent{SchemaVersion: contract.Version, ID: k.id, Name: k.name,
				Installed: contract.No, Capabilities: map[string]contract.Answer{}})
		}
	}
	return agents
}

// describe asks the installed agent what it can do, when the Core knows how to ask.
func describe(id, name, path string) contract.Agent {
	agent := contract.Agent{SchemaVersion: contract.Version, ID: id, Name: name, Capabilities: map[string]contract.Answer{}}
	agent.Installed = contract.Yes
	agent.ManagedBy = owner(id, path)
	if downloads(path) {
		agent.Installed = contract.Unknown
	} else if a := adapters[id]; a.probe != nil {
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

// ask runs a program with these options and returns what it prints, or nothing when it fails.
func ask(path string, options ...string) string {
	out, _, code := call(path, options...)
	if code != 0 {
		return ""
	}
	return out
}

// call runs a program and returns what it prints on each stream and its exit code, -1 when it gave none.
func call(path string, options ...string) (stdout, stderr string, code int) {
	ctx, cancel := context.WithTimeout(context.Background(), askTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, path, options...)
	cmd.WaitDelay = time.Second // a child of the program may keep its output open
	cmd.Dir = os.TempDir()      // not the user's project, whose settings could play a part
	// mise's stand-ins for programs may install a missing version when they are run
	cmd.Env = append(os.Environ(), "MISE_AUTO_INSTALL=false", "MISE_EXEC_AUTO_INSTALL=false")
	var out, errs bytes.Buffer
	cmd.Stdout, cmd.Stderr = &out, &errs
	var exit *exec.ExitError
	if err := cmd.Run(); errors.As(err, &exit) {
		code = exit.ExitCode()
	} else if err != nil {
		code = -1
	}
	return out.String(), errs.String(), code
}
