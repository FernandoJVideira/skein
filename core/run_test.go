package main

import (
	"bytes"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"skein-core/contract"
)

// report is what Claude Code 2.1.331 printed for a task with a subagent, without the parts nobody reads.
const report = `{"type":"result","subtype":"success","is_error":false,"result":"pear","num_turns":2,"duration_ms":2596,
"total_cost_usd":0.0353,"permission_denials":[],"modelUsage":{
"claude-sonnet-5-5":{"inputTokens":2,"outputTokens":4,"cacheReadInputTokens":0,"cacheCreationInputTokens":13092,"provider":"firstParty","costBasis":"list"},
"claude-haiku-5-5":{"inputTokens":1227,"outputTokens":182,"cacheReadInputTokens":25464,"cacheCreationInputTokens":10381,"provider":"firstParty","costBasis":"list"}}}`

// worker is a Claude that prints the output for a task, after keeping its arguments.
func worker(output, end string) string {
	return claude("2.1.331", fullHelp) + `case $1 in --version | --help) exit ;; esac
printf '%s\n' "$@" >"${0%/*}/claude.asked"
@cat@ <<'END'
` + output + "\nEND\n" + end + "\n"
}

func runs(t *testing.T, args ...string) (contract.Result, int) {
	t.Helper()
	var out, errs bytes.Buffer
	code := run(append([]string{"run"}, args...), &out, &errs)
	result, err := contract.Read[contract.Result](out.Bytes())
	if err != nil {
		t.Fatalf("%v: code %d, printed %q, said %q", err, code, out.String(), errs.String())
	}
	return result, code
}

func TestRun(t *testing.T) {
	dir := machine(t, map[string]string{"claude": worker(report, ""), "brain": brain(oneNote)})
	result, code := runs(t, "claude", "why the invoice export?")
	if code != 0 || result.Status != "succeeded" || result.Summary != "pear" || len(result.Limitations) != 0 {
		t.Errorf("code %d: %+v", code, result)
	}
	if result.ChangedFiles != nil || result.Checks != nil {
		t.Error("claims to know what was changed or checked")
	}
	usage := result.Usage
	if len(usage.Models) != 2 || *usage.Models[0].Model != "claude-haiku-5-5" || *usage.Models[0].CacheReadTokens != 25464 ||
		*usage.Models[1].CacheWriteTokens != 13092 || *usage.CostUSD != 0.0353 || usage.CostBasis != "estimated" ||
		*usage.Turns != 2 || *usage.DurationMS != 2596 || usage.TaskID != result.TaskID {
		t.Errorf("usage: %+v", usage)
	}

	data, _ := os.ReadFile(filepath.Join(dir, "claude.asked"))
	asked := string(data)
	if !strings.HasPrefix(asked, "--print\n--output-format\njson\n--append-system-prompt\n") ||
		!strings.HasSuffix(asked, "\n--\nwhy the invoice export?\n") || !strings.Contains(asked, "Exports are XLSX") {
		t.Errorf("asked %s", asked)
	}
}

func TestRunWithAHelper(t *testing.T) {
	dir := machine(t, map[string]string{"claude": worker(report, ""), "brain": brain(oneNote)})
	asked := func() string {
		data, _ := os.ReadFile(filepath.Join(dir, "claude.asked"))
		return string(data)
	}
	start := "--agents\n" + claudeHelper + "\n--print\n--output-format\njson\n"

	result, code := runs(t, "--assist", "claude", "why the invoice export?")
	if code != 0 || len(result.Limitations) != 0 {
		t.Errorf("code %d: %+v", code, result)
	}
	if got := asked(); !strings.HasPrefix(got, start+"--append-system-prompt\n") ||
		!strings.HasSuffix(got, "\n--\nwhy the invoice export?\n") || !strings.Contains(got, "Exports are XLSX") {
		t.Errorf("asked %s", got)
	}
	runs(t, "--assist", "--no-notes", "claude", "a task")
	if got := asked(); got != start+"--\na task\n" {
		t.Errorf("no notes: asked %q", got)
	}
}

func TestRunWorksAlone(t *testing.T) {
	old := func(script string) string { return strings.Replace(script, "2.1.331", "2.1.99", 1) }
	tests := []struct {
		name, id, script, status string
		code                     int
	}{
		{"Codex", "codex", codexWorker(codexRefused, ""), "partial", exitPartial},
		{"no helper option", "claude", strings.Replace(worker(report, ""), "--agents", "", 1), "succeeded", 0},
		{"older", "claude", old(worker(report, "")), "succeeded", 0},
		{"no result", "claude", old(worker("hello", "")), "failed", 1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dir := machine(t, map[string]string{test.id: test.script})
			var out, errs bytes.Buffer
			code := run([]string{"run", "--assist", "--no-notes", test.id, "a task"}, &out, &errs)
			result, err := contract.Read[contract.Result](out.Bytes())
			if err != nil || code != test.code || result.Status != test.status ||
				!slices.Contains(result.Limitations, "no helper: the agent worked alone") {
				t.Errorf("%v: code %d: %+v", err, code, result)
			}
			if !strings.Contains(errs.String(), "can have a helper, so it works alone") {
				t.Errorf("said %q", errs.String())
			}
			if asked, _ := os.ReadFile(filepath.Join(dir, test.id+".asked")); len(asked) == 0 || strings.Contains(string(asked), "--agents") {
				t.Errorf("asked %q", asked)
			}
		})
	}
}

func TestRunThatDoesNotSucceed(t *testing.T) {
	denied := `{"type":"result","is_error":false,"result":"I could not","permission_denials":[{"tool_name":"Bash","tool_input":{"command":"private"}},{"tool_name":"Bash"}],"modelUsage":{}}`
	tests := []struct {
		name, output, end string
		status            string
		limitations       []string
	}{
		{"refused a tool", denied, "", "partial", []string{"not allowed: Bash"}},
		{"stopped early", `{"type":"result","is_error":true,"errors":["Reached maximum number of turns (1)"],"modelUsage":{}}`, "exit 1", "failed", []string{"Reached maximum number of turns (1)"}},
		{"says yes, ends badly", report, "exit 1", "failed", []string{"the agent ended with an error"}},
		{"no JSON", "hello", "", "failed", []string{"the agent gave no result that could be read", "the agent did not report its usage"}},
		{"other JSON", `{"type":"error"}`, "", "failed", []string{"the agent gave no result that could be read", "the agent did not report its usage"}},
		{"no usage", `{"type":"result","is_error":false,"result":"ok"}`, "", "succeeded", []string{"the agent did not report its usage"}},
	}
	codes := map[string]int{"succeeded": 0, "partial": 3, "failed": 1}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			machine(t, map[string]string{"claude": worker(test.output, test.end)})
			result, code := runs(t, "claude", "a task")
			if result.Status != test.status || code != codes[test.status] || !slices.Equal(result.Limitations, test.limitations) {
				t.Errorf("code %d: %+v", code, result)
			}
			if strings.HasSuffix(test.name, "usage") && (result.Usage.CostUSD != nil || result.Usage.Turns != nil || result.Usage.CostBasis != "unknown") {
				t.Errorf("usage is made up: %+v", result.Usage)
			}
		})
	}
}

func TestRunCancelled(t *testing.T) {
	old := stopWait
	stopWait = time.Second
	defer func() { stopWait = old }()
	for id, script := range map[string]string{"claude": worker(report, "@sleep@ 20"), "codex": codexWorker(codexRefused, "@sleep@ 20")} {
		t.Run(id, func(t *testing.T) {
			dir := machine(t, map[string]string{id: script})
			go func() {
				for range 100 {
					time.Sleep(50 * time.Millisecond)
					if _, err := os.Stat(filepath.Join(dir, id+".asked")); err == nil {
						syscall.Kill(os.Getpid(), syscall.SIGTERM)
						return
					}
				}
			}()
			start := time.Now()
			result, code := runs(t, id, "a task")
			if code != 1 || result.Status != "cancelled" {
				t.Errorf("code %d: %+v", code, result)
			}
			if took := time.Since(start); took > 10*time.Second {
				t.Errorf("took %s", took)
			}
		})
	}
}

func TestRunRefuses(t *testing.T) {
	noJSON := claude("2.1.331", strings.ReplaceAll(fullHelp, `"json"`, ""))
	for says, args := range map[string][]string{"needs a task": {"run", "claude"}, "without a conversation": {"run", "claude", "a task"}} {
		machine(t, map[string]string{"claude": noJSON})
		var out, errs bytes.Buffer
		if code := run(args, &out, &errs); code == 0 || out.Len() > 0 || !strings.Contains(errs.String(), says) {
			t.Errorf("%v: code %d, said %q", args, code, errs.String())
		}
	}

	machine(t, map[string]string{"opencode": ""})
	var out, errs bytes.Buffer
	if code := run([]string{"run", "opencode", "a task"}, &out, &errs); code != 1 || !strings.Contains(errs.String(), "not supported yet") {
		t.Errorf("opencode: code %d, said %q", code, errs.String())
	}
}
