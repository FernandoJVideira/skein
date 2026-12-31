package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"skein-core/contract"
)

const oneNote = `{"schema_version":1,"outcome":"retrieve","vault":"/v","results":[
{"path":"projects/shop/decisions/x.md","line":5,"date":"2026-04-19","status":"accepted","extract":"Exports are XLSX","matches":["invoice","export"]},
{"path":"projects/shop/topics/y.md","line":9,"extract":"Something else","matches":["export"]},
{"path":"projects/shop/topics/z.conflict-1.md","line":9,"conflict":true,"extract":"A copy","matches":["invoice","export"]}]}`

func brain(answer string) string {
	return `printf '%s\n' "$PWD" "$@" >>"${0%/*}/brain.asked"` + "\n@cat@ <<'END'\n" + answer + "\nEND\nexit 1\n"
}

// start runs the command and returns what the agent would have been started with.
func start(t *testing.T, args ...string) (argv []string, code int, errs string) {
	t.Helper()
	old := become
	defer func() { become = old }()
	become = func(_ string, with []string, env []string) error {
		if !slices.Equal(env, os.Environ()) {
			t.Error("the agent gets another environment")
		}
		argv = with
		return nil
	}
	var out, stderr bytes.Buffer
	code = run(append([]string{"start"}, args...), &out, &stderr)
	if out.Len() > 0 {
		t.Errorf("printed %q", out.String())
	}
	return argv, code, stderr.String()
}

func TestStartWithNotes(t *testing.T) {
	dir := machine(t, map[string]string{"claude": claude("2.1.331", fullHelp), "brain": brain(oneNote)})
	folder, _ := filepath.EvalSymlinks(t.TempDir())
	t.Chdir(folder)
	const task = "--why is the invoice export $(a) spreadsheet?"
	argv, code, errs := start(t, "--project", "shop", "claude", task)
	if code != 0 || errs != "" {
		t.Fatalf("code %d: %s", code, errs)
	}
	if len(argv) != 5 || argv[0] != "claude" || argv[1] != "--append-system-prompt" || argv[3] != "--" || argv[4] != task {
		t.Fatalf("started %q", argv)
	}
	if !strings.Contains(argv[2], "- projects/shop/decisions/x.md:5 (2026-04-19, accepted): Exports are XLSX\n") {
		t.Errorf("the note is missing: %s", argv[2])
	}
	if strings.Contains(argv[2], "Something else") || strings.Contains(argv[2], "A copy") {
		t.Errorf("a note too many: %s", argv[2])
	}
	asked, _ := os.ReadFile(filepath.Join(dir, "brain.asked"))
	if want := folder + "\nfind\n--json\n--project\nshop\n--\n" + task + "\n"; string(asked) != want {
		t.Errorf("asked %q, want %q", asked, want)
	}
}

func TestStartAnswersOfTheBrain(t *testing.T) {
	answer := func(outcome, results string) string {
		return brain(`{"schema_version":1,"outcome":"` + outcome + `","vault":"/v","results":[` + results + `]}`)
	}
	one := `{"path":"a.md","line":1,"extract":"Uses redis","matches":["redis"]}`
	tests := []struct {
		name, brain, task string
		says              string // empty: the agent gets the task only
	}{
		{"nothing found", answer("skip", ""), "a long task here", "Nothing clearly matched"},
		{"one word of a longer task", answer("retrieve", one), "a long redis task", "Nothing clearly matched"},
		{"one word of a short task", answer("retrieve", one), "about redis", "a.md:1 (undated): Uses redis"},
		{"several projects", answer("ambiguous", ""), "a long task here", "More than one project"},
		{"no vault", answer("unavailable", ""), "a long task here", ""},
		{"no command", "", "a long task here", ""},
		{"wrong use", "exit 64", "a long task here", ""},
		{"not JSON", brain("hello"), "a long task here", ""},
		{"another version", brain(`{"schema_version":2,"outcome":"skip","vault":"/v","results":[]}`), "a long task here", ""},
		{"an unknown outcome", answer("maybe", ""), "a long task here", ""},
		{"a broken result", answer("retrieve", `{"path":"","line":0,"extract":"x","matches":["a","b"]}`), "a long task here", ""},
		{"hangs", "@sleep@ 20", "a long task here", ""},
	}
	old := brainTimeout
	defer func() { brainTimeout = old }()
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			programs := map[string]string{"claude": claude("2.1.331", fullHelp)}
			if test.brain != "" {
				programs["brain"] = test.brain
			}
			machine(t, programs)
			// macOS checks a new script on its first run, which can take over a second.
			brainTimeout = 30 * time.Second
			if strings.HasSuffix(test.name, "hangs") {
				brainTimeout = time.Second
			}
			argv, code, errs := start(t, "claude", test.task)
			if code != 0 || errs != "" {
				t.Fatalf("code %d: %s", code, errs)
			}
			if test.says == "" {
				if !slices.Equal(argv, []string{"claude", "--", test.task}) {
					t.Errorf("started %q", argv)
				}
			} else if len(argv) != 5 || !strings.Contains(argv[2], test.says) {
				t.Errorf("started %q", argv)
			}
		})
	}
}

func TestStartWithoutLooking(t *testing.T) {
	noContext := claude("2.1.331", strings.ReplaceAll(fullHelp, "--append-system-prompt", ""))
	tests := []struct {
		name, claude string
		args, argv   []string
		says         string
	}{
		{"no task", claude("2.1.331", fullHelp), []string{"claude"}, []string{"claude"}, ""},
		{"empty task", claude("2.1.331", fullHelp), []string{"claude", "  "}, []string{"claude"}, ""},
		{"no notes wanted", claude("2.1.331", fullHelp), []string{"--no-notes", "claude", "a task"}, []string{"claude", "--", "a task"}, ""},
		{"says nothing about itself", "exit 1", []string{"claude", "a task"}, []string{"claude", "--", "a task"}, "starts without them"},
		{"takes no notes", noContext, []string{"claude", "a task"}, []string{"claude", "--", "a task"}, "starts without them"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dir := machine(t, map[string]string{"claude": test.claude, "brain": brain(oneNote)})
			argv, code, errs := start(t, test.args...)
			if code != 0 || !slices.Equal(argv, test.argv) {
				t.Errorf("code %d, started %q", code, argv)
			}
			if (test.says == "") != (errs == "") || !strings.Contains(errs, test.says) {
				t.Errorf("said %q", errs)
			}
			if _, err := os.Stat(filepath.Join(dir, "brain.asked")); err == nil {
				t.Error("looked in the notes")
			}
		})
	}
}

func TestStartEveryAgent(t *testing.T) {
	const task = "--yolo is a task, $(not) an option"
	want := map[string][]string{
		"claude":       {"--", task},
		"codex":        {"--", task},
		"opencode":     {"--prompt", task},
		"agy":          {"--prompt-interactive", task},
		"copilot":      {"--interactive", task},
		"cursor-agent": {"agent", "--", task},
		"grok":         {"--", task},
		"muse":         {"--", task},
		"omp":          {"--", task},
		"ori":          {"code", "--interactive", "--prompt", task},
		"pi":           {" " + task},
	}
	for _, k := range known {
		dir := machine(t, map[string]string{k.id: `echo "$@" >>"${0%/*}/ran"`, "brain": brain(oneNote)})
		alone := []string{k.id}
		if k.id == "ori" {
			alone = append(alone, "code")
		}
		if argv, code, errs := start(t, k.id); code != 0 || errs != "" || !slices.Equal(argv, alone) {
			t.Errorf("%s: code %d, started %q, said %q", k.id, code, argv, errs)
		}
		if k.id == "crush" {
			continue
		}
		if argv, code, _ := start(t, "--no-notes", k.id, task); code != 0 || !slices.Equal(argv, append([]string{k.id}, want[k.id]...)) {
			t.Errorf("%s: code %d, started %q", k.id, code, argv)
		}
		if _, err := os.Stat(filepath.Join(dir, "ran")); err == nil && k.id != "claude" && k.id != "codex" {
			t.Errorf("%s was run to ask what it can do", k.id)
		}
	}
}

func TestStartWithAHelper(t *testing.T) {
	machine(t, map[string]string{"claude": claude("2.1.331", fullHelp), "brain": brain(oneNote)})
	const task = "why the invoice export?"
	argv, code, errs := start(t, "--assist", "claude", task)
	if code != 0 || errs != "" || len(argv) != 7 ||
		!slices.Equal(argv, []string{"claude", "--agents", claudeHelper, "--append-system-prompt", argv[4], "--", task}) ||
		!strings.Contains(argv[4], "Exports are XLSX") {
		t.Errorf("code %d, started %q, said %q", code, argv, errs)
	}
	argv, code, errs = start(t, "--assist", "--no-notes", "claude", task)
	if code != 0 || errs != "" || !slices.Equal(argv, []string{"claude", "--agents", claudeHelper, "--", task}) {
		t.Errorf("no notes: code %d, started %q, said %q", code, argv, errs)
	}
	argv, _, _ = start(t, "--no-notes", "claude", task)
	if !slices.Equal(argv, []string{"claude", "--", task}) {
		t.Errorf("without --assist: %q", argv)
	}
	for _, args := range [][]string{{"--assist"}, {"--assist", "claude"}, {"--assist", "claude", "  "}} {
		if argv, code, errs := start(t, args...); argv != nil || code != exitUsage || !strings.Contains(errs, "--assist needs a task") {
			t.Errorf("%q: code %d, started %q, said %q", args, code, argv, errs)
		}
	}
}

func TestHelper(t *testing.T) {
	var agents map[string]map[string]any
	if err := json.Unmarshal([]byte(claudeHelper), &agents); err != nil {
		t.Fatal(err)
	}
	helper := agents["skein-helper"]
	if len(agents) != 1 || len(helper) != 3 || helper["description"] == "" || helper["prompt"] == "" {
		t.Errorf("got %v", agents)
	}
	if tools := []any{"Read", "Grep", "Glob"}; !reflect.DeepEqual(helper["tools"], tools) {
		t.Errorf("tools %v", helper["tools"])
	}
}

func TestStartWorksAlone(t *testing.T) {
	const says = "can have a helper, so it works alone\n"
	tests := []struct{ name, id, script string }{
		{"Codex", "codex", codexWorker(codexRefused, "")},
		{"no helper option", "claude", claude("2.1.331", strings.ReplaceAll(fullHelp, "--agents", ""))},
		{"older", "claude", claude("2.1.99", fullHelp)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			machine(t, map[string]string{test.id: test.script})
			argv, code, errs := start(t, "--assist", "--no-notes", test.id, "a task")
			if code != 0 || !slices.Equal(argv, []string{test.id, "--", "a task"}) || !strings.HasSuffix(errs, says) {
				t.Errorf("code %d, started %q, said %q", code, argv, errs)
			}
			var out, stderr bytes.Buffer
			run([]string{"start", "--dry-run", "--assist", "--no-notes", test.id, "a task"}, &out, &stderr)
			if !strings.Contains(out.String(), `"mode": "direct"`) {
				t.Errorf("got %s", out.String())
			}
		})
	}
}

func TestStartRefuses(t *testing.T) {
	tests := []struct {
		name string
		args []string
		code int
		says string
	}{
		{"no agent and no default", nil, 1, "skein-core default <agent>"},
		{"not an agent", []string{"vim"}, exitUsage, "no such agent"},
		{"several arguments", []string{"claude", "fix", "it"}, exitUsage, "in quotes"},
		{"wrong option", []string{"--what", "claude"}, exitUsage, "what"},
		{"not installed", []string{"claude"}, 1, "not installed"},
		{"no safe way to take a task", []string{"crush", "a task"}, 1, "cannot start with a task"},
	}
	for _, test := range tests {
		machine(t, map[string]string{"crush": "", "vim": ""})
		if argv, code, errs := start(t, test.args...); argv != nil || code != test.code || !strings.Contains(errs, test.says) {
			t.Errorf("%s: code %d, started %q, said %q", test.name, code, argv, errs)
		}
	}

	machine(t, map[string]string{"claude": ""})
	old := become
	defer func() { become = old }()
	become = func(string, []string, []string) error { return errors.New("no") }
	var out, errs bytes.Buffer
	if code := run([]string{"start", "claude"}, &out, &errs); code != 1 || !strings.Contains(errs.String(), "did not start") {
		t.Errorf("code %d, said %q", code, errs.String())
	}
}

func TestDryRun(t *testing.T) {
	machine(t, map[string]string{"claude": claude("2.1.331", fullHelp), "brain": brain(oneNote)})
	old := become
	defer func() { become = old }()
	become = func(string, []string, []string) error { t.Error("started"); return nil }
	var out, errs bytes.Buffer
	if code := run([]string{"start", "--dry-run", "claude", "why the invoice export?"}, &out, &errs); code != 0 || errs.Len() > 0 {
		t.Fatalf("code %d: %s", code, errs.String())
	}
	var plan struct {
		Task, Context json.RawMessage
		Command       []string
	}
	if err := json.Unmarshal(out.Bytes(), &plan); err != nil {
		t.Fatal(err)
	}
	task, err := contract.Read[contract.Task](plan.Task)
	if err != nil {
		t.Fatal(err)
	}
	found, err := contract.Read[contract.Context](plan.Context)
	if err != nil {
		t.Fatal(err)
	}
	if found.TaskID != task.ID || task.Mode != "direct" || len(found.Items) != 1 || len(plan.Command) != 5 {
		t.Errorf("got %s", out.String())
	}

	out.Reset()
	run([]string{"start", "--dry-run", "--assist", "claude", "why the invoice export?"}, &out, &errs)
	if !strings.Contains(out.String(), `"mode": "assisted"`) || errs.Len() > 0 {
		t.Errorf("got %s, said %q", out.String(), errs.String())
	}
}
