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
	"regexp"
	"strconv"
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
}

var adapters = map[string]adapter{
	"claude": {probeClaude, claudeArgs},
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

// claudeTested is the version whose JSON output was seen to report usage, which its help does not tell.
var claudeTested = [3]int{2, 1, 331}

// probeClaude believes the help of the installed version. What the help does not mention is unknown,
// not no: it may only be undocumented.
func probeClaude(path string) (string, map[string]contract.Answer) {
	version := versionPattern.FindString(ask(path, "--version"))
	help := ask(path, "--help")
	words := map[string]bool{}
	for _, word := range strings.FieldsFunc(help, func(r rune) bool { return strings.ContainsRune(" \t\r\n,()\"", r) }) {
		words[word] = true
	}
	answer := func(yes bool) contract.Answer {
		if yes {
			return contract.Yes
		}
		return contract.Unknown
	}
	unattended := words["--print"] && words["--output-format"] && words["json"]
	return version, map[string]contract.Answer{
		contract.CanTask:       answer(words["[prompt]"]),
		contract.CanContext:    answer(words["--append-system-prompt"]),
		contract.CanUnattended: answer(unattended),
		contract.CanUsage:      answer(unattended && sameSeries(version, claudeTested)),
	}
}

// claudeArgs has no option that changes what Claude asks before it acts.
func claudeArgs(objective, notes string) []string {
	var args []string
	if notes != "" {
		args = append(args, "--append-system-prompt", notes)
	}
	return append(args, "--", objective)
}

var versionPattern = regexp.MustCompile(`\d+\.\d+\.\d+`)

// sameSeries reports whether version is the tested one or a later patch of it.
func sameSeries(version string, tested [3]int) bool {
	parts := strings.Split(version, ".")
	if len(parts) != 3 {
		return false
	}
	var n [3]int
	for i, part := range parts {
		n[i], _ = strconv.Atoi(part)
	}
	return n[0] == tested[0] && n[1] == tested[1] && n[2] >= tested[2]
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
