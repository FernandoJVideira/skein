package main

import (
	"bytes"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"skein-core/contract"
)

const fullHelp = `Usage: claude [options] [command] [prompt]
  --append-system-prompt <prompt>  Add text
  --agents <json-or-file>  Define agents
  --output-format <format>  "text" (default), "json" (single result)
  -p, --print  Print response and exit`

// Looked up before a test replaces PATH. The Nix build sandbox has nothing in /bin but sh.
var tools = func() map[string]string {
	found := map[string]string{}
	for _, name := range []string{"cat", "chmod", "rm", "sleep"} {
		if path, err := exec.LookPath(name); err == nil {
			found[name] = path
		}
	}
	return found
}()

// withTools puts the tool's path where a stand-in says @name@.
func withTools(t *testing.T, script string) string {
	t.Helper()
	for _, name := range []string{"cat", "chmod", "rm", "sleep"} {
		if mark := "@" + name + "@"; strings.Contains(script, mark) {
			if tools[name] == "" {
				t.Fatalf("the stand-ins need %s, which is not in PATH", name)
			}
			script = strings.ReplaceAll(script, mark, tools[name])
		}
	}
	return script
}

// machine makes a PATH that holds only the given programs, by name and script.
func machine(t *testing.T, programs map[string]string) string {
	t.Helper()
	dir := t.TempDir()
	for name, script := range programs {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("#!/bin/sh\n"+withTools(t, script)), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("PATH", dir)
	// Never the real home, where the default agent and mise's installs are
	t.Setenv("HOME", t.TempDir())
	t.Setenv("MISE_DATA_DIR", "")
	t.Setenv("XDG_DATA_HOME", "")
	return dir
}

func claude(version, help string) string {
	return "case $1 in\n--version) echo '" + version + "' ;;\n--help) echo '" + help + "' ;;\nesac\n"
}

// answers runs the command and returns what it says about each agent.
func answers(t *testing.T, options ...string) map[string]contract.Agent {
	t.Helper()
	var out, errs bytes.Buffer
	if code := run(append([]string{"agents", "--json"}, options...), &out, &errs); code != 0 || errs.Len() > 0 {
		t.Fatalf("code %d: %s", code, errs.String())
	}
	var list []json.RawMessage
	if err := json.Unmarshal(out.Bytes(), &list); err != nil {
		t.Fatal(err)
	}
	agents := map[string]contract.Agent{}
	for _, record := range list {
		agent, err := contract.Read[contract.Agent](record)
		if err != nil {
			t.Fatal(err)
		}
		agents[agent.ID] = agent
	}
	return agents
}

func TestClaudeCapabilities(t *testing.T) {
	const y, u = contract.Yes, contract.Unknown
	without := func(text string) string { return strings.ReplaceAll(fullHelp, text, "") }
	tests := []struct {
		name, script, version            string
		task, context, unattended, usage contract.Answer
		subagents                        contract.Answer
	}{
		{"tested version", claude("2.1.331 (Claude Code)", fullHelp), "2.1.331", y, y, y, y, y},
		{"later patch", claude("2.1.400 (Claude Code)", fullHelp), "2.1.400", y, y, y, y, y},
		{"older", claude("2.1.99 (Claude Code)", fullHelp), "2.1.99", y, y, y, u, u},
		{"next series", claude("2.2.0 (Claude Code)", fullHelp), "2.2.0", y, y, y, u, u},
		{"no context option", claude("2.1.331", without("--append-system-prompt")), "2.1.331", y, u, y, y, y},
		{"only a longer option", claude("2.1.331", strings.ReplaceAll(fullHelp, "--append-system-prompt", "--append-system-prompt-file")), "2.1.331", y, u, y, y, y},
		{"no JSON", claude("2.1.331", without(`"json"`)), "2.1.331", y, y, u, u, u},
		{"no version", claude("hello", fullHelp), "", y, y, y, u, u},
		{"no helper option", claude("2.1.331", without("--agents")), "2.1.331", y, y, y, y, u},
		{"only the singular option", claude("2.1.331", strings.ReplaceAll(fullHelp, "--agents", "--agent")), "2.1.331", y, y, y, y, u},
		{"fails", "echo 2.1.331 " + "--append-system-prompt; exit 1", "", u, u, u, u, u},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			machine(t, map[string]string{"claude": test.script})
			agent, ok := answers(t)["claude"]
			if !ok {
				t.Fatal("not found")
			}
			version := ""
			if agent.Version != nil {
				version = *agent.Version
			}
			if version != test.version {
				t.Errorf("version %q, want %q", version, test.version)
			}
			for name, want := range map[string]contract.Answer{"task": test.task, "context": test.context, "unattended": test.unattended, "usage": test.usage, "subagents": test.subagents} {
				if got := agent.Can(name); got != want {
					t.Errorf("%s: %s, want %s", name, got, want)
				}
			}
		})
	}
}

func TestOthersAreListedButNotRun(t *testing.T) {
	dir := machine(t, map[string]string{"opencode": `: >"$0.ran"`, "vim": ""})
	agents := answers(t)
	other, ok := agents["opencode"]
	if !ok || len(agents) != 1 {
		t.Fatalf("found %v", agents)
	}
	if other.Version != nil || other.Can(contract.CanTask) != contract.Unknown {
		t.Errorf("something is claimed about an agent nobody checked: %+v", other)
	}
	if _, err := os.Stat(filepath.Join(dir, "opencode.ran")); err == nil {
		t.Error("opencode was run")
	}
}

func TestScriptsThatDownloadAreNotRun(t *testing.T) {
	for _, line := range []string{"mise use -g claude", "pnpm dlx --package claude true"} {
		dir := machine(t, map[string]string{"claude": `: >"$0.ran"` + "\nexit\n" + line + "\n"})
		if agent := answers(t)["claude"]; agent.Can(contract.CanTask) != contract.Unknown {
			t.Errorf("%s: %+v", line, agent)
		}
		if _, err := os.Stat(filepath.Join(dir, "claude.ran")); err == nil {
			t.Errorf("%s: the script was run", line)
		}
	}
}

func TestInstalled(t *testing.T) {
	dir := machine(t, map[string]string{"claude": `: >"$0.ran"` + "\nexit\nmise use -g claude\n", "codex": ""})
	agents := answers(t)
	if len(agents) != 2 || agents["claude"].Installed != contract.Unknown || agents["codex"].Installed != contract.Yes {
		t.Errorf("without --all: %+v", agents)
	}
	agents = answers(t, "--all")
	if len(agents) != len(known) || agents["claude"].Installed != contract.Unknown || agents["codex"].Installed != contract.Yes {
		t.Errorf("with --all: %+v", agents)
	}
	if crush := agents["crush"]; crush.Installed != contract.No || crush.ManagedBy != "" || crush.Version != nil || len(crush.Capabilities) != 0 {
		t.Errorf("missing agent: %+v", crush)
	}
	if _, err := os.Stat(filepath.Join(dir, "claude.ran")); err == nil {
		t.Error("the download script was run")
	}
	var out bytes.Buffer
	run([]string{"agents", "--all"}, &out, &out)
	if !strings.Contains(out.String(), "\ncrush (Crush), not installed\ncursor-agent") {
		t.Errorf("got:\n%s", out.String())
	}
}

func TestAgentThatHangs(t *testing.T) {
	old := askTimeout
	askTimeout = 100 * time.Millisecond
	defer func() { askTimeout = old }()
	machine(t, map[string]string{"claude": "@sleep@ 20"})
	start := time.Now()
	if agent := answers(t)["claude"]; agent.Can(contract.CanTask) != contract.Unknown {
		t.Errorf("%+v", agent)
	}
	if took := time.Since(start); took > 8*time.Second {
		t.Errorf("took %s", took)
	}
}

func TestText(t *testing.T) {
	machine(t, map[string]string{"claude": claude("2.1.331", fullHelp), "opencode": ""})
	var out bytes.Buffer
	run([]string{"agents"}, &out, &out)
	want := "claude (Claude Code), 2.1.331, managed by unknown\n  task yes, context yes, unattended yes, usage yes, subagents yes\n" +
		"opencode (OpenCode), version unknown, managed by unknown\n  not checked: everything unknown\n"
	if out.String() != want {
		t.Errorf("got:\n%s", out.String())
	}

	machine(t, nil)
	out.Reset()
	if code := run([]string{"agents"}, &out, &out); code != 0 || out.String() != "no agent found\n" {
		t.Errorf("code %d: %s", code, out.String())
	}
	out.Reset()
	if run([]string{"agents", "--json"}, &out, &out); out.String() != "[]\n" {
		t.Errorf("got %s", out.String())
	}
}

func TestWrongUse(t *testing.T) {
	for _, args := range [][]string{{}, {"nothing"}, {"agents", "claude"}, {"agents", "--what"}} {
		var out, errs bytes.Buffer
		if code := run(args, &out, &errs); code != exitUsage || out.Len() > 0 || errs.Len() == 0 {
			t.Errorf("%v: code %d, %q", args, code, out.String())
		}
	}
}

func TestSignedIn(t *testing.T) {
	old := askTimeout
	defer func() { askTimeout = old }()
	const y, n, u = contract.Yes, contract.No, contract.Unknown
	status := func(command, body string) string { return `[ "$*" = "` + command + `" ] || exit 0` + "\n" + body }
	claude := func(body string) string { return status("auth status", body) }
	codex := func(body string) string { return status("login status", body) }
	tests := []struct {
		name, id, script string
		want             contract.Answer
		says             string
	}{
		{"claude in", "claude", claude(`echo '{"loggedIn": true}'`), y, ", signed in\n"},
		{"claude out", "claude", claude(`echo '{"loggedIn": false}'; exit 1`), n, ", not signed in\n"},
		{"claude broken", "claude", claude(`echo '{"loggedIn": '`), u, ""},
		{"claude null", "claude", claude(`echo '{"loggedIn": null}'`), u, ""},
		{"claude another exit code", "claude", claude(`echo '{"loggedIn": false}'; exit 2`), u, ""},
		{"claude hangs", "claude", claude("@sleep@ 20"), u, ""},
		{"codex in", "codex", codex("echo 'Logged in' >&2"), y, ", signed in\n"},
		{"codex out", "codex", codex("echo 'Not logged in' >&2; exit 1"), n, ", not signed in\n"},
		{"codex broken settings", "codex", codex("echo 'Error loading configuration' >&2; exit 1"), u, ""},
		{"codex another exit code", "codex", codex("echo 'Not logged in' >&2; exit 2"), u, ""},
		{"codex hangs", "codex", codex("@sleep@ 20"), u, ""},
		{"no such feature", "opencode", "exit 1", "", ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			machine(t, map[string]string{test.id: test.script})
			// macOS checks a new script on its first run, which can take over a second.
			askTimeout = 30 * time.Second
			if strings.HasSuffix(test.name, "hangs") {
				askTimeout = 500 * time.Millisecond
			}
			if got := answers(t)[test.id].SignedIn; got != test.want {
				t.Errorf("%q, want %q", got, test.want)
			}
			var out bytes.Buffer
			run([]string{"agents"}, &out, &out)
			first, _, _ := strings.Cut(out.String(), "\n")
			if test.says == "" && strings.Contains(first, "signed in") || !strings.Contains(first+"\n", test.says) {
				t.Errorf("got %q", first)
			}
		})
	}
}

func TestAccountStaysWithTheAgent(t *testing.T) {
	machine(t, map[string]string{"claude": `[ "$*" = "auth status" ] || exit 0
echo '{"loggedIn": true, "email": "someone@example.com", "orgName": "Some Name", "subscriptionType": "someplan"}'`})
	for _, args := range [][]string{{"agents"}, {"agents", "--json"}} {
		var out bytes.Buffer
		run(args, &out, &out)
		for _, private := range []string{"someone", "Some Name", "someplan"} {
			if strings.Contains(out.String(), private) {
				t.Errorf("%v shows %q", args, private)
			}
		}
	}
}
