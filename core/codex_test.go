package main

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"skein-core/contract"
)

const codexHelp = `Usage: codex [OPTIONS] [PROMPT]`

const codexExecHelp = `Usage: codex exec [OPTIONS] [PROMPT]
      --json  Print events as JSONL`

func codex(version, help, execHelp string) string {
	return `case "$*" in
--version) echo '` + version + `' ;;
--help) echo '` + help + `' ;;
"exec --help") echo '` + execHelp + `' ;;
esac
`
}

// codexWorker is a Codex that prints the output for a task, after keeping its arguments.
func codexWorker(output, end string) string {
	return codex("codex-cli 0.180.0", codexHelp, codexExecHelp) + `case "$*" in --version | --help | "exec --help") exit ;; esac
printf '%s\n' "$@" >"${0%/*}/codex.asked"
@cat@ <<'END'
` + output + "\nEND\n" + end + "\n"
}

// codexRefused is what Codex 0.180.0 printed when a file change and a command were refused, with made-up paths.
const codexRefused = `{"type":"thread.started","thread_id":"01a2cc1f-0000-7000-8000-000000000000"}
{"type":"item.completed","item":{"id":"item_0","type":"error","message":"clamping hook timeout","severity":"warning"}}
{"type":"turn.started"}
{"type":"item.completed","item":{"id":"item_1","type":"agent_message","text":"I'll try each action once, in order.","phase":"commentary"}}
{"type":"item.started","item":{"id":"item_2","type":"tool_call","tool":"exec"}}
{"type":"item.started","item":{"id":"item_3","type":"file_change","changes":[{"path":"/tmp/x/outside.txt","kind":"add"}],"status":"in_progress"}}
{"type":"item.completed","item":{"id":"item_3","type":"file_change","changes":[{"path":"/tmp/x/outside.txt","kind":"add"}],"status":"failed"}}
{"type":"item.completed","item":{"id":"item_2","type":"tool_call","tool":"exec"}}
{"type":"item.started","item":{"id":"item_5","type":"command_execution","command":"/bin/zsh -lc 'touch /tmp/x/outside2.txt'","aggregated_output":"","exit_code":null,"status":"in_progress"}}
{"type":"item.completed","item":{"id":"item_5","type":"command_execution","command":"/bin/zsh -lc 'touch /tmp/x/outside2.txt'","aggregated_output":"","exit_code":null,"status":"failed"}}
{"type":"item.completed","item":{"id":"item_6","type":"agent_message","text":"Both approval requests failed, so neither file was created.","phase":"final_answer"}}
{"type":"turn.completed","usage":{"input_tokens":48329,"cached_input_tokens":43249,"cache_write_input_tokens":0,"output_tokens":138,"reasoning_output_tokens":0}}`

func TestCodexCapabilities(t *testing.T) {
	const y, u = contract.Yes, contract.Unknown
	tests := []struct {
		name, script, version            string
		task, context, unattended, usage contract.Answer
	}{
		{"tested version", codex("codex-cli 0.180.0", codexHelp, codexExecHelp), "0.180.0", y, y, y, y},
		{"later patch", codex("codex-cli 0.180.3", codexHelp, codexExecHelp), "0.180.3", y, y, y, y},
		{"next series", codex("codex-cli 0.181.0", codexHelp, codexExecHelp), "0.181.0", y, y, y, u},
		{"no JSON", codex("codex-cli 0.180.0", codexHelp, "Usage: codex exec [PROMPT]"), "0.180.0", y, y, u, u},
		{"no prompt", codex("codex-cli 0.180.0", "Usage: codex", codexExecHelp), "0.180.0", u, u, y, y},
		{"no version", codex("hello", codexHelp, codexExecHelp), "", y, y, y, u},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			machine(t, map[string]string{"codex": test.script})
			agent := answers(t)["codex"]
			version := ""
			if agent.Version != nil {
				version = *agent.Version
			}
			if version != test.version {
				t.Errorf("version %q, want %q", version, test.version)
			}
			for name, want := range map[string]contract.Answer{"task": test.task, "context": test.context, "unattended": test.unattended, "usage": test.usage} {
				if got := agent.Can(name); got != want {
					t.Errorf("%s: %s, want %s", name, got, want)
				}
			}
		})
	}
}

func TestCodexStartWithNotes(t *testing.T) {
	machine(t, map[string]string{"codex": codex("codex-cli 0.180.0", codexHelp, codexExecHelp), "brain": brain(oneNote)})
	const task = "--why is the invoice export a spreadsheet?"
	argv, code, errs := start(t, "codex", task)
	if code != 0 || errs != "" || len(argv) != 3 || argv[0] != "codex" || argv[1] != "--" {
		t.Fatalf("code %d, started %q, said %q", code, argv, errs)
	}
	if !strings.HasPrefix(argv[2], task+"\n\n") || !strings.Contains(argv[2], "Exports are XLSX") {
		t.Errorf("prompt: %s", argv[2])
	}
}

func TestCodexRun(t *testing.T) {
	dir := machine(t, map[string]string{"codex": codexWorker(codexRefused, "")})
	result, code := runs(t, "--no-notes", "codex", "-a task")
	if code != exitPartial || result.Status != "partial" || result.Summary != "Both approval requests failed, so neither file was created." {
		t.Errorf("code %d: %+v", code, result)
	}
	if asked, _ := os.ReadFile(filepath.Join(dir, "codex.asked")); string(asked) != "exec\n--json\n--\n-a task\n" {
		t.Errorf("asked %q", asked)
	}
}

func TestCodexReport(t *testing.T) {
	const (
		done      = `{"type":"turn.completed","usage":{"input_tokens":10,"cached_input_tokens":4,"cache_write_input_tokens":1,"output_tokens":3}}`
		message   = `{"type":"item.completed","item":{"type":"agent_message","text":"ok"}}`
		lostError = `{"type":"error","message":"lost the stream"}`
		file      = "a file change was refused or failed"
		command   = "a command was refused or did not start"
		agents    = "the usage leaves out the agents that Codex started"
		repeated  = "the usage may leave out calls that Codex repeated"
		reconnect = `{"type":"error","message":"Reconnecting... 1/2 (stream disconnected before completion: stream closed before response.completed)"}`
	)
	item := func(text string) string { return `{"type":"item.completed","item":` + text + "}\n" }
	// input, cache read, cache write, output; -1 is unknown
	usual := []int64{5, 4, 1, 3}
	tests := []struct {
		name, output, status string
		limitations          []string
		tokens               []int64 // nil: nothing reported
	}{
		{"success", message + "\n" + done, "succeeded", nil, usual},
		{"the real refusals", codexRefused, "partial", []string{file, command}, []int64{5080, 43249, 0, 138}},
		{"refused file changes", item(`{"type":"file_change","status":"declined"}`) + item(`{"type":"file_change","status":"failed"}`) + done, "partial", []string{file}, usual},
		{"command that did not start", item(`{"type":"command_execution","status":"failed","exit_code":null}`) + done, "partial", []string{command}, usual},
		{"command that failed", item(`{"type":"command_execution","status":"failed","exit_code":1}`) + done, "succeeded", nil, usual},
		{"declined command", item(`{"type":"command_execution","status":"declined","exit_code":-1}`) + done, "partial", []string{command}, usual},
		{"failed turn", `{"type":"turn.failed","error":{"message":"no quota"}}`, "failed", []string{"no quota"}, nil},
		{"error, then success", reconnect + "\n" + done, "succeeded", []string{repeated}, usual},
		{"error and refusal, then success", reconnect + "\n" + item(`{"type":"file_change","status":"failed"}`) + done, "partial", []string{file, repeated}, usual},
		{"error, then failed turn", lostError + "\n" + `{"type":"turn.failed","error":{"message":"no quota"}}`, "failed", []string{"no quota"}, nil},
		{"error item", item(`{"type":"error","message":"a warning"}`) + done, "succeeded", nil, usual},
		{"error alone", `{"type":"error","message":"first"}` + "\n" + lostError, "failed", []string{"lost the stream"}, nil},
		{"broken line", "{\"type\":\nwarning: no\n" + message + "\n{\"type\":\"new.event\",\"item\":7}\n" + done, "succeeded", nil, usual},
		{"all zero", `{"type":"turn.completed","usage":{"input_tokens":0,"cached_input_tokens":0,"output_tokens":0}}`, "succeeded", nil, nil},
		{"no usage", `{"type":"turn.completed"}`, "succeeded", nil, nil},
		{"no cache write", `{"type":"turn.completed","usage":{"input_tokens":10,"cached_input_tokens":4,"output_tokens":3}}`, "succeeded", nil, []int64{6, 4, -1, 3}},
		{"no cached input", `{"type":"turn.completed","usage":{"input_tokens":10,"output_tokens":3}}`, "succeeded", nil, []int64{-1, -1, -1, 3}},
		{"more cached than input", `{"type":"turn.completed","usage":{"input_tokens":3,"cached_input_tokens":4}}`, "succeeded", nil, []int64{-1, 4, -1, -1}},
		{"subagent", item(`{"type":"collab_tool_call","tool":"spawn_agent","status":"completed"}`) + item(`{"type":"collab_tool_call","tool":"spawn_agent","status":"completed"}`) + done, "succeeded", []string{agents}, usual},
		{"line over 1 MB", item(`{"type":"command_execution","status":"completed","exit_code":0,"aggregated_output":"`+strings.Repeat("a", 2<<20)+`"}`) + done, "succeeded", nil, usual},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			result := contract.Result{}
			if !codexReport([]byte(test.output), &result) {
				t.Fatal("no result")
			}
			if result.Status != test.status || !slices.Equal(result.Limitations, test.limitations) {
				t.Errorf("%s, %q", result.Status, result.Limitations)
			}
			if strings.Contains(result.Summary+strings.Join(result.Limitations, " "), "/tmp/") {
				t.Error("a command or a path is in the result")
			}
			var tokens []int64
			for _, m := range result.Usage.Models {
				if m.Model != nil || m.Provider != nil {
					t.Error("a model or a provider is made up")
				}
				for _, n := range []*int64{m.InputTokens, m.CacheReadTokens, m.CacheWriteTokens, m.OutputTokens} {
					if n == nil {
						tokens = append(tokens, -1)
					} else {
						tokens = append(tokens, *n)
					}
				}
			}
			if !slices.Equal(tokens, test.tokens) {
				t.Errorf("tokens %v, want %v", tokens, test.tokens)
			}
		})
	}

	for _, output := range []string{"", "hello", message, item(`{"type":"file_change","status":"failed"}`)} {
		result := contract.Result{Status: "failed"}
		if codexReport([]byte(output), &result) || result.Summary != "" || result.Limitations != nil {
			t.Errorf("%q: %+v", output, result)
		}
	}
}
