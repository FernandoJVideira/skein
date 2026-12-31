package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"skein-core/contract"
)

func readOpenCode(_, folder string, t *tally, record *contract.AgentUsage) {
	record.LimitsUnknown = ptr(unsupported)
	if _, err := entries(folder); err != nil {
		t.unknown = unreadable
		return
	}
	// Newer versions keep sessions in SQLite, older ones in one JSON file per message
	database := filepath.Join(folder, "opencode.db")
	if info, err := os.Stat(database); err == nil && info.Mode().IsRegular() {
		if t.unknown = readOpenCodeDatabase(database, t); t.unknown != "" {
			return
		}
	}
	messages := filepath.Join(folder, "storage", "message")
	sessions, err := entries(messages)
	t.check(err)
	for _, session := range sessions {
		files, err := entries(filepath.Join(messages, session.Name()))
		t.check(err)
		for _, entry := range files {
			path := filepath.Join(messages, session.Name(), entry.Name())
			if !strings.HasSuffix(path, ".json") || !t.recent(path) {
				continue
			}
			file := t.open(path)
			if file == nil {
				continue
			}
			var message struct {
				Role    string `json:"role"`
				ModelID string `json:"modelID"`
				Time    struct {
					Created int64 `json:"created"`
				} `json:"time"`
				Tokens struct {
					Input     int64 `json:"input"`
					Output    int64 `json:"output"`
					Reasoning int64 `json:"reasoning"`
					Cache     struct {
						Read  int64 `json:"read"`
						Write int64 `json:"write"`
					} `json:"cache"`
				} `json:"tokens"`
			}
			err := json.NewDecoder(file).Decode(&message)
			file.Close()
			t.check(err)
			if err == nil && message.Role == "assistant" && message.Time.Created > 0 {
				used := message.Tokens
				t.add(time.UnixMilli(message.Time.Created), shortModel(message.ModelID),
					used.Input+used.Output+used.Reasoning+used.Cache.Read+used.Cache.Write)
			}
		}
	}
}

// shortModel drops a provider's prefix: anthropic/claude-sonnet-4 is claude-sonnet-4.
func shortModel(model string) string {
	if _, name, found := strings.Cut(model, "/"); found {
		return name
	}
	return model
}

// readOpenCodeDatabase counts the messages in the database with the sqlite3 program, which sums them, so
// that no conversation crosses the pipe. It returns why it could not.
func readOpenCodeDatabase(database string, t *tally) string {
	sqlite, err := exec.LookPath("sqlite3")
	if err != nil {
		return sqlite3Absent
	}
	query := func(sql string, rows any) bool {
		ctx, cancel := context.WithTimeout(context.Background(), askTimeout)
		defer cancel()
		// No sqliterc of the user's, which could change what is printed
		cmd := exec.CommandContext(ctx, sqlite, "-readonly", "-batch", "-init", os.DevNull, "-json",
			"-cmd", ".timeout 2000", database, sql)
		cmd.WaitDelay = time.Second
		out, err := cmd.Output()
		if err != nil {
			return false
		}
		return len(out) == 0 || json.Unmarshal(out, rows) == nil // no rows print nothing
	}

	var tables []struct{ Name string }
	if !query("SELECT name FROM sqlite_master WHERE name IN ('session_message', 'session_v2', 'message')", &tables) {
		return unreadable
	}
	has := map[string]bool{}
	for _, table := range tables {
		has[table.Name] = true
	}

	// Each message as at, model and tokens. A row that is not JSON counts as an empty one.
	const valid = "CASE WHEN json_valid(data) THEN data ELSE '{}' END AS d"
	number := func(path string) string { return "COALESCE(json_extract(d, '$.tokens." + path + "'), 0)" }
	tokens := strings.Join([]string{number("input"), number("output"), number("reasoning"),
		number("cache.read"), number("cache.write")}, " + ")
	since := t.starts[0].UnixMilli()
	var parts []string
	v2 := has["session_message"] && has["session_v2"]
	if v2 {
		// A forked session starts with copies of older messages, which OpenCode leaves out this way too
		parts = append(parts, fmt.Sprintf(`SELECT m.time_created AS at, json_extract(d, '$.model.id') AS model, %s AS tokens
FROM (SELECT session_id, time_created, %s FROM session_message WHERE type = 'assistant' AND time_created >= %d) m
JOIN session_v2 s ON s.id = m.session_id
WHERE s.fork_session_id IS NULL OR m.time_created >= s.time_created`, tokens, valid, since))
	}
	if has["message"] {
		moved := ""
		if v2 {
			moved = " AND id NOT IN (SELECT id FROM session_message)"
		}
		parts = append(parts, fmt.Sprintf(`SELECT time_created AS at, json_extract(d, '$.modelID') AS model, %s AS tokens
FROM (SELECT time_created, %s FROM message WHERE time_created >= %d%s)
WHERE json_extract(d, '$.role') = 'assistant'`, tokens, valid, since, moved))
	}
	if len(parts) == 0 {
		return unreadable
	}

	// The days are worked out here, so that they are the same as for the other agents
	day := "CASE"
	for i := len(t.starts) - 1; i > 0; i-- {
		day += fmt.Sprintf(" WHEN at >= %d THEN %d", t.starts[i].UnixMilli(), i)
	}
	var sums []struct {
		Day    int
		Model  any
		Tokens float64
	}
	if !query(fmt.Sprintf("SELECT %s ELSE 0 END AS day, model, SUM(tokens) AS tokens FROM (%s) WHERE tokens > 0 GROUP BY 1, 2",
		day, strings.Join(parts, " UNION ALL ")), &sums) {
		return unreadable
	}
	for _, sum := range sums {
		model, _ := sum.Model.(string)
		t.add(t.starts[min(max(sum.Day, 0), usageDays)], shortModel(model), int64(sum.Tokens))
	}
	return ""
}
