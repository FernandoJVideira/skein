package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"skein-core/contract"
)

// moment reads a timestamp as the logs write them: ISO 8601 text, or seconds since 1970. It is zero, and
// so before every day that is counted, when there is none.
func moment(raw json.RawMessage, zone *time.Location) time.Time {
	var seconds float64
	if json.Unmarshal(raw, &seconds) == nil && seconds > 0 {
		return time.UnixMilli(int64(seconds * 1000))
	}
	var text string
	if json.Unmarshal(raw, &text) != nil {
		return time.Time{}
	}
	if at, err := time.Parse(time.RFC3339Nano, text); err == nil {
		return at
	}
	at, _ := time.ParseInLocation("2006-01-02T15:04:05.999999999", text, zone)
	return at
}

// Claude Code

func readClaude(home, folder string, t *tally, record *contract.AgentUsage) {
	if plan := claudePlan(home); plan != "" {
		record.Plan = &plan
	}
	record.Limits, record.LimitsUnknown = claudeLimits(home, t.now)

	seen := map[[2]string]bool{} // a message is logged again when a conversation is resumed
	var log lines
	count := func(line []byte) {
		if !bytes.Contains(line, []byte(`"assistant"`)) {
			return
		}
		var entry struct {
			Type      string          `json:"type"`
			RequestID string          `json:"requestId"`
			UUID      string          `json:"uuid"`
			Timestamp json.RawMessage `json:"timestamp"`
			Message   struct {
				ID    string          `json:"id"`
				Model string          `json:"model"`
				Usage json.RawMessage `json:"usage"`
			} `json:"message"`
		}
		if json.Unmarshal(line, &entry) != nil || entry.Type != "assistant" {
			return
		}
		raw := string(entry.Message.Usage)
		var used struct {
			Input      int64 `json:"input_tokens"`
			Output     int64 `json:"output_tokens"`
			CacheWrite int64 `json:"cache_creation_input_tokens"`
			CacheRead  int64 `json:"cache_read_input_tokens"`
		}
		if raw == "" || raw == "null" || raw == "{}" || json.Unmarshal(entry.Message.Usage, &used) != nil {
			return
		}
		key := [2]string{"", entry.UUID}
		if entry.Message.ID != "" {
			key = [2]string{entry.Message.ID, entry.RequestID}
		}
		if seen[key] {
			return
		}
		seen[key] = true
		// "<synthetic>" is a message that no model wrote
		if model := entry.Message.Model; model != "" && !strings.HasPrefix(model, "<") {
			t.add(moment(entry.Timestamp, t.now.Location()), claudeModelName(model),
				used.Input+used.Output+used.CacheWrite+used.CacheRead)
		}
	}
	t.walk(folder, 0, func(name string) bool { return strings.HasSuffix(name, ".jsonl") }, func(path string) {
		if file := t.open(path); file != nil {
			defer file.Close()
			// Every usage has a field of this name. An underscore is rare in a log, so it is quick to find.
			t.check(log.with(file, count, `_tokens"`))
		}
	})
}

var dateStamp = regexp.MustCompile(`^\d{8}$`)

// claudeModelName turns claude-opus-5-5 into Opus 5.5, and claude-haiku-4-5-20251001 into Haiku 4.5.
func claudeModelName(model string) string {
	var family, version []string
	for _, part := range strings.Split(strings.TrimPrefix(model, "claude-"), "-") {
		switch {
		case dateStamp.MatchString(part):
		case part != "" && strings.Trim(part, "0123456789") == "":
			version = append(version, part)
		case part != "":
			family = append(family, strings.ToUpper(part[:1])+strings.ToLower(part[1:]))
		}
	}
	if name := strings.TrimSpace(strings.Join(family, " ") + " " + strings.Join(version, ".")); name != "" {
		return name
	}
	return model
}

var maxTier = regexp.MustCompile(`max_(\d+)x`)

// claudePlan reads the three fields that name the subscription, and nothing else about the account.
func claudePlan(home string) string {
	data, err := os.ReadFile(filepath.Join(home, ".claude.json"))
	if err != nil {
		return ""
	}
	var file struct {
		Account struct {
			UserTier         string `json:"userRateLimitTier"`
			OrganizationTier string `json:"organizationRateLimitTier"`
			Organization     string `json:"organizationType"`
		} `json:"oauthAccount"`
	}
	json.Unmarshal(data, &file) // a field of another type leaves the others
	tier := file.Account.UserTier
	if tier == "" {
		tier = file.Account.OrganizationTier
	}
	if match := maxTier.FindStringSubmatch(strings.ToLower(tier)); match != nil {
		return "MAX " + match[1] + "X"
	}
	return map[string]string{"claude_pro": "PRO", "claude_max": "MAX", "claude_team": "TEAM",
		"claude_enterprise": "ENTERPRISE"}[file.Account.Organization]
}

// claudeLimits reads what skein-claude-statusline saved.
func claudeLimits(home string, now time.Time) ([]contract.UsageLimit, *string) {
	limits := []contract.UsageLimit{}
	data, err := os.ReadFile(filepath.Join(xdg("XDG_CACHE_HOME", home, ".cache"), "skein", "agents", "claude-rate-limits.json"))
	if errors.Is(err, fs.ErrNotExist) {
		return limits, ptr(notSetUp)
	}
	var saved map[string]json.RawMessage
	if err != nil || json.Unmarshal(data, &saved) != nil {
		return limits, ptr(unreadable)
	}
	for _, window := range []struct {
		name    string
		minutes int64
	}{{"five_hour", 300}, {"seven_day", 7 * 24 * 60}} {
		var limit struct {
			Used     *float64 `json:"used_percentage"`
			ResetsAt float64  `json:"resets_at"`
		}
		// Claude Code drops a window once it has reset
		if json.Unmarshal(saved[window.name], &limit) == nil && limit.Used != nil && limit.ResetsAt > float64(now.Unix()) {
			limits = append(limits, contract.UsageLimit{WindowMinutes: ptr(window.minutes), UsedPercent: *limit.Used,
				ResetsAt: int64(limit.ResetsAt)})
		}
	}
	return limits, nil
}

// Codex

type codexWindow struct {
	Used     *float64 `json:"used_percent"`
	Minutes  float64  `json:"window_minutes"`
	ResetsAt float64  `json:"resets_at"`
	ResetsIn *float64 `json:"resets_in_seconds"`
}

type codexLimits struct {
	Primary   *codexWindow `json:"primary"`
	Secondary *codexWindow `json:"secondary"`
}

func readCodex(_, folder string, t *tally, record *contract.AgentUsage) {
	var latest codexLimits
	latestAt := time.Unix(0, 0)
	var model string
	var previous int64 // the log holds running totals of each session
	count := func(line []byte) {
		var entry struct {
			Type      string          `json:"type"`
			Timestamp json.RawMessage `json:"timestamp"`
			Payload   struct {
				Type  string `json:"type"`
				Model string `json:"model"`
				Info  struct {
					Total struct {
						Tokens *int64 `json:"total_tokens"`
					} `json:"total_token_usage"`
				} `json:"info"`
				Limits json.RawMessage `json:"rate_limits"` // apart, so that a new shape keeps the tokens
			} `json:"payload"`
		}
		if json.Unmarshal(line, &entry) != nil {
			return
		}
		if entry.Type == "turn_context" && entry.Payload.Model != "" {
			model = entry.Payload.Model
		}
		if entry.Payload.Type != "token_count" {
			return
		}
		at := moment(entry.Timestamp, t.now.Location())
		if total := entry.Payload.Info.Total.Tokens; total != nil {
			t.add(at, model, *total-previous)
			previous = *total
		}
		if at.IsZero() {
			at = time.Unix(0, 0)
		}
		// Codex also logs records without any window, which would hide the limits it reported before
		var l codexLimits
		if json.Unmarshal(entry.Payload.Limits, &l) == nil && (l.Primary != nil || l.Secondary != nil) && !at.Before(latestAt) {
			latest, latestAt = l, at
		}
	}
	var log lines
	fits := func(name string) bool {
		return strings.HasPrefix(name, "rollout-") && strings.HasSuffix(name, ".jsonl")
	}
	t.walk(folder, 0, fits, func(path string) {
		if file := t.open(path); file != nil {
			defer file.Close()
			model, previous = "", 0
			// The ends of token_count and turn_context, which are quicker to find than their starts
			t.check(log.with(file, count, `_count"`, `_context"`))
		}
	})

	for _, window := range []*codexWindow{latest.Primary, latest.Secondary} {
		if window == nil || window.Used == nil {
			continue
		}
		resetsAt := window.ResetsAt
		if resetsAt == 0 && window.ResetsIn != nil {
			resetsAt = float64(latestAt.Unix()) + *window.ResetsIn
		}
		if resetsAt <= float64(t.now.Unix()) {
			continue
		}
		limit := contract.UsageLimit{UsedPercent: *window.Used, ResetsAt: int64(resetsAt)}
		if window.Minutes >= 1 {
			limit.WindowMinutes = ptr(int64(math.Round(window.Minutes)))
		}
		record.Limits = append(record.Limits, limit)
	}
}

// Gemini CLI

func readGemini(_, folder string, t *tally, record *contract.AgentUsage) {
	record.LimitsUnknown = ptr(unsupported)
	count := func(data []byte) {
		var message struct {
			Type      string          `json:"type"`
			Model     string          `json:"model"`
			Timestamp json.RawMessage `json:"timestamp"`
			Tokens    struct {
				Total    *int64 `json:"total"`
				Input    int64  `json:"input"`
				Output   int64  `json:"output"`
				Thoughts int64  `json:"thoughts"`
				Tool     int64  `json:"tool"`
			} `json:"tokens"`
		}
		if json.Unmarshal(data, &message) != nil || message.Type != "gemini" {
			return
		}
		tokens := message.Tokens.Input + message.Tokens.Output + message.Tokens.Thoughts + message.Tokens.Tool
		if message.Tokens.Total != nil {
			tokens = *message.Tokens.Total
		}
		t.add(moment(message.Timestamp, t.now.Location()), message.Model, tokens)
	}
	projects, err := entries(folder)
	if err != nil {
		t.unknown = unreadable
		return
	}
	var log lines
	for _, project := range projects {
		chats := filepath.Join(folder, project.Name(), "chats")
		files, err := entries(chats)
		t.check(err) // not every project has chats
		for _, entry := range files {
			path := filepath.Join(chats, entry.Name())
			if ok, _ := filepath.Match("session-*.json*", entry.Name()); !ok || !t.recent(path) {
				continue
			}
			file := t.open(path)
			if file == nil {
				continue
			}
			if strings.HasSuffix(path, ".jsonl") {
				t.check(log.with(file, count, `"gemini"`))
			} else {
				var chat struct {
					Messages []json.RawMessage `json:"messages"`
				}
				data, err := io.ReadAll(file)
				if err == nil {
					err = json.Unmarshal(data, &chat)
				}
				t.check(err)
				if err == nil {
					for _, message := range chat.Messages {
						count(message)
					}
				}
			}
			file.Close()
		}
	}
}
