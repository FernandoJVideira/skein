package main

import (
	"bytes"
	"encoding/json"
	"slices"
	"strings"

	"skein-core/contract"
)

// codexTested is the version whose JSON output was seen to report usage, which its help does not tell.
var codexTested = [3]int{0, 180, 0}

func probeCodex(path string) (string, map[string]contract.Answer) {
	version := versionPattern.FindString(ask(path, "--version"))
	prompt := helpWords(ask(path, "--help"))["[PROMPT]"]
	exec := helpWords(ask(path, "exec", "--help"))
	unattended := exec["[PROMPT]"] && exec["--json"]
	return version, map[string]contract.Answer{
		contract.CanTask:       answer(prompt),
		contract.CanContext:    answer(prompt),
		contract.CanUnattended: answer(unattended),
		contract.CanUsage:      answer(unattended && sameSeries(version, codexTested)),
	}
}

// codexSignedIn: a failure that is not the plain "Not logged in", such as a broken config.toml, tells nothing.
func codexSignedIn(path string) contract.Answer {
	_, errs, code := call(path, "login", "status")
	switch {
	case code == 0:
		return contract.Yes
	case code == 1 && strings.Contains(errs, "Not logged in"):
		return contract.No
	}
	return contract.Unknown
}

// codexArgs puts the notes in the prompt: Codex's only other way is deprecated and replaces the user's developer_instructions.
func codexArgs(objective, notes string) []string {
	if notes != "" {
		objective += "\n\n" + notes
	}
	return []string{"--", objective}
}

// codexUnattendedArgs leaves approval, sandbox, trust and the Git check alone.
func codexUnattendedArgs(objective, notes string) []string {
	return append([]string{"exec", "--json"}, codexArgs(objective, notes)...)
}

// codexReport reads the JSON Lines of `codex exec --json`. Without an end of the turn or an error, the result stays as it was.
func codexReport(output []byte, result *contract.Result) bool {
	var summary, status, failure, lastError string
	var limitations []string
	var models []contract.ModelUsage
	var refused, sawError bool
	limit := func(text string) {
		if !slices.Contains(limitations, text) {
			limitations = append(limitations, text)
		}
	}
	// Not a bufio.Scanner: a line can hold megabytes of a command's output
	for line := range bytes.Lines(output) {
		var event struct {
			Type    string `json:"type"`
			Message string `json:"message"`
			Error   struct {
				Message string `json:"message"`
			} `json:"error"`
			Item struct {
				Type     string `json:"type"`
				Status   string `json:"status"`
				Text     string `json:"text"`
				Tool     string `json:"tool"`
				ExitCode *int   `json:"exit_code"`
			} `json:"item"`
			Usage codexUsage `json:"usage"`
		}
		if json.Unmarshal(line, &event) != nil {
			continue
		}
		switch event.Type {
		case "item.completed":
			switch item := event.Item; item.Type {
			case "agent_message":
				summary = item.Text
			case "file_change":
				if item.Status == "failed" || item.Status == "declined" {
					refused = true
					limit("a file change was refused or failed")
				}
			case "command_execution":
				// With an exit code the command ran, and its failing is ordinary work
				if item.Status == "declined" || item.Status == "failed" && item.ExitCode == nil {
					refused = true
					limit("a command was refused or did not start")
				}
			case "collab_tool_call":
				if item.Tool == "spawn_agent" && item.Status == "completed" {
					limit("the usage leaves out the agents that Codex started")
				}
			}
		case "turn.completed":
			status, models = "succeeded", event.Usage.models()
		case "turn.failed":
			status, failure = "failed", event.Error.Message
		case "error":
			sawError, lastError = true, event.Message
		}
	}

	// An error may be followed by a retry that works, so it counts only when the turn never ended
	if status == "" {
		if !sawError {
			return false
		}
		status, failure = "failed", lastError
	}
	if status == "succeeded" && refused {
		status = "partial"
	}
	if sawError && status != "failed" {
		limit("the usage may leave out calls that Codex repeated")
	}
	if failure != "" {
		limit(failure)
	}
	result.Summary, result.Status, result.Usage.Models = summary, status, models
	result.Limitations = append(result.Limitations, limitations...)
	return true
}

type codexUsage struct {
	Input      *int64 `json:"input_tokens"` // the cached ones included
	CacheRead  *int64 `json:"cached_input_tokens"`
	CacheWrite *int64 `json:"cache_write_input_tokens"`
	Output     *int64 `json:"output_tokens"` // the reasoning ones included
}

// models is nil when every number is missing or zero: then nothing was reported.
func (u codexUsage) models() []contract.ModelUsage {
	given := func(n *int64) bool { return n != nil && *n != 0 }
	if !given(u.Input) && !given(u.CacheRead) && !given(u.CacheWrite) && !given(u.Output) {
		return nil
	}
	used := contract.ModelUsage{OutputTokens: u.Output, CacheReadTokens: u.CacheRead, CacheWriteTokens: u.CacheWrite}
	if u.Input != nil && u.CacheRead != nil {
		input := *u.Input - *u.CacheRead
		if u.CacheWrite != nil {
			input -= *u.CacheWrite
		}
		if input >= 0 {
			used.InputTokens = &input
		}
	}
	return []contract.ModelUsage{used}
}
