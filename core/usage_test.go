package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"testing/iotest"
	"time"
	_ "time/tzdata" // the build of a Nix package has no zones of its own

	"skein-core/contract"
)

// usageHome is an empty home folder, and a time in it after a change of the clocks.
func usageHome(t *testing.T) (string, time.Time) {
	t.Helper()
	zone, err := time.LoadLocation("Europe/Lisbon")
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("XDG_CACHE_HOME", "")
	t.Setenv("XDG_DATA_HOME", "")
	// The clocks went back on 25 October 2026
	return t.TempDir(), time.Date(2026, 10, 28, 0, 30, 0, 0, zone)
}

func put(t *testing.T, path, text string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func dayTokens(record contract.AgentUsage) (tokens []int64) {
	for _, day := range record.Days {
		tokens = append(tokens, day.Tokens)
	}
	return tokens
}

func modelTokens(record contract.AgentUsage) string {
	var parts []string
	for _, model := range record.Models {
		name := "null"
		if model.Name != nil {
			name = *model.Name
		}
		parts = append(parts, fmt.Sprintf("%s %d", name, model.Tokens))
	}
	return strings.Join(parts, ", ")
}

func text(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

func claudeLine(id, at, model string, tokens int) string {
	return fmt.Sprintf(`{"type":"assistant","requestId":"r","timestamp":%q,"message":{"id":%q,"model":%q,"usage":{"input_tokens":%d,"cache_read_input_tokens":null}}}`+"\n",
		at, id, model, tokens)
}

func TestClaudeUsage(t *testing.T) {
	home, now := usageHome(t)
	log := claudeLine("a", "2026-10-21T22:30:00Z", "claude-opus-5-5", 1000) + // 23:30 on the 21st, before the first day
		claudeLine("b", "2026-10-21T23:30:00Z", "claude-opus-5-5", 1) + // 00:30 on the 22nd
		claudeLine("c", "2026-10-24T23:30:00Z", "claude-opus-5-5", 2) + // 00:30 on the 25th, a day of 25 hours
		claudeLine("d", "2026-10-25T23:30:00Z", "claude-haiku-4-5-20251001", 4) + // 23:30 on the 25th
		claudeLine("e", "2026-10-28T00:10:00Z", "claude-opus-5-5", 8) +
		claudeLine("e", "2026-10-28T00:10:00Z", "claude-opus-5-5", 8) + // logged again
		claudeLine("f", "2026-10-28T00:10:00Z", "<synthetic>", 500) +
		"{\"type\":\"assistant\", \"input_tokens\" broken\n" +
		`{"type":"assistant","message":"input_tokens"}` + "\n" +
		claudeLine("g", "2026-10-28T00:10:00Z", strings.Repeat("x", 600<<10), 16) + // longer than what is read at once
		claudeLine("h", "2026-10-28T00:10:00Z", "claude-opus-5-5", 32)
	put(t, home+"/.claude/projects/-shop/one.jsonl", log)
	put(t, home+"/.claude/projects/-shop/again/two.jsonl", claudeLine("e", "2026-10-28T00:10:00Z", "claude-opus-5-5", 8))
	put(t, home+"/.claude.json", `{"oauthAccount":{"userRateLimitTier":"default_claude_max_20x","organizationType":"claude_max",
		"emailAddress":"someone@example.com","displayName":"Some One","accountUuid":"11111111-2222"},"projects":{"/home/some/secret":{}}}`)
	put(t, home+"/.cache/skein/agents/claude-rate-limits.json", fmt.Sprintf(
		`{"five_hour":{"used_percentage":6,"resets_at":%d},"seven_day":{"used_percentage":40,"resets_at":%d}}`,
		now.Unix()-1, now.Unix()+100))

	records := findUsage(home, now, nil)
	if len(records) != 1 {
		t.Fatalf("%+v", records)
	}
	r := records[0]
	if want := []int64{1, 0, 0, 6, 0, 0, 56}; !reflect.DeepEqual(dayTokens(r), want) {
		t.Errorf("days %v, want %v", dayTokens(r), want)
	}
	if r.Days[0].Date != "2026-10-22" || r.Days[3].Date != "2026-10-25" || r.Days[6].Date != "2026-10-28" {
		t.Errorf("dates %+v", r.Days)
	}
	if got := modelTokens(r); !strings.HasPrefix(got, "Opus 5.5 43, X") || !strings.HasSuffix(got, "Haiku 4.5 4") {
		t.Errorf("models %.80s", got)
	}
	if text(r.Plan) != "MAX 20X" {
		t.Errorf("plan %q", text(r.Plan))
	}
	want := []contract.UsageLimit{{WindowMinutes: ptr(int64(10080)), UsedPercent: 40, ResetsAt: now.Unix() + 100}}
	if !reflect.DeepEqual(r.Limits, want) || r.LimitsUnknown != nil {
		t.Errorf("limits %+v %q", r.Limits, text(r.LimitsUnknown))
	}

	var out, errs bytes.Buffer
	t.Setenv("HOME", home)
	if code := run([]string{"usage", "--json", "claude"}, &out, &errs); code != 0 {
		t.Fatalf("%d: %s", code, errs.String())
	}
	run([]string{"usage"}, &out, &errs)
	for _, private := range []string{"someone@", "Some One", "11111111", "secret", home} {
		if strings.Contains(out.String()+errs.String(), private) {
			t.Errorf("the output holds %q", private)
		}
	}
}

func codexLine(at string, total int, limits string) string {
	return fmt.Sprintf(`{"type":"event_msg","timestamp":%q,"payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":%d}},"rate_limits":%s}}`+"\n",
		at, total, limits)
}

func TestCodexUsage(t *testing.T) {
	home, now := usageHome(t)
	limits := fmt.Sprintf(`{"primary":{"used_percent":8,"window_minutes":300,"resets_at":%d},"secondary":{"used_percent":23,"resets_in_seconds":600000}}`, now.Unix()+100)
	put(t, home+"/.codex/sessions/2026/10/rollout-a.jsonl",
		codexLine("2026-10-20T10:00:00Z", 100, "null")+ // only the start of the running total
			codexLine("2026-10-26T10:00:00Z", 150, "null")+
			`{"type":"turn_context","payload":{"model":"gpt-x"}}`+"\n"+
			codexLine("2026-10-27T10:00:00Z", 170, limits)+
			codexLine("2026-10-27T11:00:00Z", 170, `{"limit_id":"premium","primary":null,"secondary":null}`))
	put(t, home+"/.codex/sessions/2026/10/rollout-b.jsonl", codexLine("2026-10-27T09:00:00Z", 5, "null"))

	r := findUsage(home, now, nil)[0]
	if want := []int64{0, 0, 0, 0, 50, 25, 0}; !reflect.DeepEqual(dayTokens(r), want) {
		t.Errorf("days %v, want %v", dayTokens(r), want)
	}
	if got := modelTokens(r); got != "null 55, gpt-x 20" {
		t.Errorf("models %s", got)
	}
	logged := time.Date(2026, 10, 27, 10, 0, 0, 0, time.UTC).Unix()
	want := []contract.UsageLimit{{WindowMinutes: ptr(int64(300)), UsedPercent: 8, ResetsAt: now.Unix() + 100},
		{UsedPercent: 23, ResetsAt: logged + 600000}}
	if !reflect.DeepEqual(r.Limits, want) {
		t.Errorf("limits %+v", r.Limits)
	}
	// Both windows have reset since
	if r = findUsage(home, now.AddDate(0, 0, 8), nil)[0]; len(r.Limits) != 0 || text(r.LimitsUnknown) != noRecentData {
		t.Errorf("old limits %+v %q", r.Limits, text(r.LimitsUnknown))
	}
}

func TestNoUsage(t *testing.T) {
	home, now := usageHome(t)
	if records := findUsage(home, now, nil); len(records) != 0 {
		t.Fatalf("%+v", records)
	}
	for _, dir := range []string{".claude/projects", ".codex/sessions", ".local/share/opencode", ".gemini/tmp"} {
		os.MkdirAll(filepath.Join(home, dir), 0o755)
	}
	records := findUsage(home, now, nil)
	var got []string
	for _, r := range records {
		got = append(got, r.ID+" "+text(r.LimitsUnknown))
		if len(r.Days) != 7 || r.Models == nil || len(r.Models) != 0 || r.UsageUnknown != nil {
			t.Errorf("%s: %+v", r.ID, r)
		}
		if _, err := contract.Write(r); err != nil {
			t.Error(err)
		}
	}
	want := []string{"claude not_set_up", "codex no_recent_data", "opencode unsupported", "gemini unsupported"}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("%v", got)
	}
	if records = findUsage(home, now, []string{"gemini", "codex"}); len(records) != 2 || records[0].ID != "codex" {
		t.Errorf("by name: %+v", records)
	}
}

func TestUsageCommand(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	var out, errs bytes.Buffer
	if code := run([]string{"usage", "pi"}, &out, &errs); code != exitUsage || out.Len() != 0 {
		t.Errorf("an unknown agent: %d %s", code, out.String())
	}
	if code := run([]string{"usage", "--json"}, &out, &errs); code != 0 || out.String() != "[]\n" {
		t.Errorf("no agent: %d %q", code, out.String())
	}

	out.Reset()
	record := contract.AgentUsage{ID: "codex", UsageUnknown: ptr(unreadable)}
	for _, minutes := range []int64{300, 10080, 1440, 90} {
		record.Limits = append(record.Limits, contract.UsageLimit{WindowMinutes: ptr(minutes)})
	}
	printUsage(&out, []contract.AgentUsage{record})
	for _, want := range []string{"5 hour limit:", "7 day limit:", "1 day limit:", "90 minute limit:"} {
		if !strings.Contains(out.String(), want) {
			t.Errorf("no %q in %s", want, out.String())
		}
	}
}

func TestGeminiUsage(t *testing.T) {
	home, now := usageHome(t)
	put(t, home+"/.gemini/tmp/p/chats/session-1.jsonl", `{"type":"gemini","model":"g","timestamp":"2026-10-27T10:00:00Z","tokens":{"total":5}}`+
		"\n"+`{"type":"gemini" broken`+"\n")
	put(t, home+"/.gemini/tmp/p/chats/session-2.json", `{"messages":[{"type":"user"},"text",
		{"type":"gemini","timestamp":"2026-10-27T10:00:00Z","tokens":{"input":1,"output":2,"thoughts":3,"tool":4}}]}`)
	if got := modelTokens(findUsage(home, now, nil)[0]); got != "null 10, g 5" {
		t.Errorf("models %s", got)
	}
}

func database(t *testing.T, path, sql string) {
	t.Helper()
	sqlite, err := exec.LookPath("sqlite3")
	if err != nil {
		t.Skip("the sqlite3 program is needed for this test")
	}
	os.MkdirAll(filepath.Dir(path), 0o755)
	if out, err := exec.Command(sqlite, "-init", os.DevNull, path, sql).CombinedOutput(); err != nil {
		t.Fatalf("%v: %s", err, out)
	}
}

func TestOpenCodeUsage(t *testing.T) {
	home, now := usageHome(t)
	// A name that would change a database's URI
	data := filepath.Join(home, "data ?#%")
	t.Setenv("XDG_DATA_HOME", data)
	at := func(day, hour int) int64 { return time.Date(2026, 10, day, hour, 0, 0, 0, now.Location()).UnixMilli() }
	step := func(model string, tokens int) string {
		return fmt.Sprintf(`'{"model":{"id":"%s"},"tokens":{"input":%d,"output":1,"reasoning":1,"cache":{"read":1,"write":1}}}'`, model, tokens)
	}
	v2 := fmt.Sprintf(`CREATE TABLE session_v2 (id TEXT, fork_session_id TEXT, time_created INTEGER);
CREATE TABLE session_message (id TEXT, session_id TEXT, type TEXT, time_created INTEGER, data TEXT);
INSERT INTO session_v2 VALUES ('s', NULL, %d), ('fork', 's', %d);
INSERT INTO session_message VALUES ('1', 's', 'assistant', %d, %s), ('2', 's', 'user', %d, %s),
 ('3', 'fork', 'assistant', %d, %s), ('4', 'fork', 'assistant', %d, %s), ('5', 's', 'assistant', %d, 'broken'),
 ('6', 's', 'assistant', %d, %s);`,
		at(25, 1), at(27, 1),
		at(25, 23), step("p/m", 10), at(25, 23), step("m", 100),
		at(25, 23), step("m", 100), // a copy in the fork
		at(27, 2), step("n", 20), at(27, 2),
		at(21, 23), step("m", 100)) // before the first day
	// The old layout, with the first message still in it
	v1 := func(id string, tokens int) string {
		return fmt.Sprintf(`INSERT INTO message VALUES ('%s', %d, '{"role":"assistant","modelID":"old","tokens":{"input":%d}}');`, id, at(26, 12), tokens)
	}
	old := "CREATE TABLE message (id TEXT, time_created INTEGER, data TEXT);" + v1("1", 1000) + v1("9", 7)
	database(t, data+"/opencode/opencode.db", v2+old)
	put(t, data+"/opencode/storage/message/s/msg.json", fmt.Sprintf(
		`{"role":"assistant","modelID":"file","time":{"created":%d},"tokens":{"output":2}}`, at(28, 0)))

	r := findUsage(home, now, nil)[0]
	if want := []int64{0, 0, 0, 14, 7, 24, 2}; !reflect.DeepEqual(dayTokens(r), want) || r.UsageUnknown != nil {
		t.Errorf("days %v, want %v %q", dayTokens(r), want, text(r.UsageUnknown))
	}
	if got := modelTokens(r); got != "n 24, m 14, old 7, file 2" {
		t.Errorf("models %s", got)
	}

	// Only the old layout
	os.Remove(data + "/opencode/opencode.db")
	database(t, data+"/opencode/opencode.db", old)
	if got := modelTokens(findUsage(home, now, nil)[0]); got != "old 1007, file 2" {
		t.Errorf("the old layout: %s", got)
	}

	// Without the program, and with neither table, the usage is unknown and not zero
	os.Remove(data + "/opencode/opencode.db")
	database(t, data+"/opencode/opencode.db", "CREATE TABLE other (id TEXT);")
	for path, want := range map[string]string{os.Getenv("PATH"): unreadable, t.TempDir(): sqlite3Absent} {
		t.Setenv("PATH", path)
		r = findUsage(home, now, nil)[0]
		if r.Days != nil || r.Models != nil || text(r.UsageUnknown) != want {
			t.Errorf("want %s: %+v %q", want, r, text(r.UsageUnknown))
		}
		out, err := contract.Write(r)
		var fields map[string]any
		if err != nil || json.Unmarshal(out, &fields) != nil || fields["days"] != nil {
			t.Errorf("%v: %s", err, out)
		}
	}
}

func TestOneBrokenAgent(t *testing.T) {
	home, now := usageHome(t)
	put(t, home+"/.claude/projects/p/a.jsonl", claudeLine("a", "2026-10-27T10:00:00Z", "claude-opus-5", 3))
	put(t, home+"/.local/share/opencode/opencode.db", "not a database")
	records := findUsage(home, now, nil)
	if len(records) != 2 || modelTokens(records[0]) != "Opus 5 3" || records[1].Days != nil || records[1].UsageUnknown == nil {
		t.Errorf("%+v", records)
	}
}

func TestLines(t *testing.T) {
	var log lines
	var got []string
	keep := func(line []byte) { got = append(got, string(line)) }
	if err := log.with(strings.NewReader("a x\nno\nb x"), keep, "x"); err != nil || strings.Join(got, ",") != "a x,b x" {
		t.Errorf("without a last newline: %v %q", err, got)
	}
	if err := log.with(iotest.ErrReader(os.ErrPermission), keep, "x"); err != os.ErrPermission {
		t.Errorf("a read error: %v", err)
	}
}

func TestDaysWithoutMidnight(t *testing.T) {
	for zone, c := range map[string]struct{ today, date, start string }{
		// The clocks skip from 00:00 to 01:00
		"America/Santiago": {"2026-09-09", "2026-09-06", "2026-09-06T01:00:00-03:00"},
		// The clocks go back from 01:00 to 00:00, so midnight happens twice
		"America/Havana": {"2026-11-03", "2026-11-01", "2026-11-01T00:00:00-04:00"},
	} {
		location, err := time.LoadLocation(zone)
		if err != nil {
			t.Fatal(err)
		}
		now, _ := time.ParseInLocation(time.DateOnly, c.today, location)
		days := newTally(now.Add(12 * time.Hour))
		for i, start := range days.starts {
			date := now.Add(12*time.Hour).AddDate(0, 0, i-usageDays+1).Format(time.DateOnly)
			if start.Format(time.DateOnly) != date || start.Add(-time.Second).Format(time.DateOnly) >= date {
				t.Errorf("%s: day %d starts %s, want the first moment of %s", zone, i, start, date)
			}
			if date == c.date && start.Format(time.RFC3339) != c.start {
				t.Errorf("%s: %s, want %s", zone, start.Format(time.RFC3339), c.start)
			}
		}
	}
}

func TestUnreadableData(t *testing.T) {
	home, now := usageHome(t)
	// unknown is the reason for the one agent there is, whose models are want
	check := func(what, unknown, want string) {
		t.Helper()
		r := findUsage(home, now, nil)[0]
		if text(r.UsageUnknown) != unknown || modelTokens(r) != want {
			t.Errorf("%s: %q %q", what, text(r.UsageUnknown), modelTokens(r))
		}
		os.RemoveAll(home)
	}
	chat := `{"messages":[{"type":"gemini","model":"g","timestamp":"2026-10-27T10:00:00Z","tokens":{"total":5}}]}`

	put(t, home+"/.gemini/tmp/p/chats/session-1.json", "{broken")
	put(t, home+"/.gemini/tmp/a-file", "") // not a project
	check("a broken chat", unreadable, "")
	put(t, home+"/.gemini/tmp/p/chats/session-1.json", "{broken")
	put(t, home+"/.gemini/tmp/p/chats/session-2.json", chat)
	check("a broken chat beside a good one", "", "g 5")
	put(t, home+"/.gemini/tmp/a-file", "")
	check("a file among the projects", "", "")
	put(t, home+"/.local/share/opencode/storage/message/s/msg.json", "{broken")
	check("a broken message", unreadable, "")

	if os.Geteuid() == 0 {
		t.Skip("root can read every folder")
	}
	locked := func(dir string) {
		t.Helper()
		put(t, dir+"/rollout-x.jsonl", "")
		if err := os.Chmod(dir, 0); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { os.Chmod(dir, 0o755) })
	}
	locked(home + "/.codex/sessions/2026")
	r := findUsage(home, now, nil)[0]
	if text(r.UsageUnknown) != unreadable || r.Days != nil {
		t.Errorf("a locked folder: %+v", r)
	}
	os.Chmod(home+"/.codex/sessions/2026", 0o755)
}

func TestUnexpectedLimits(t *testing.T) {
	home, now := usageHome(t)
	put(t, home+"/.codex/sessions/rollout-a.jsonl",
		codexLine("2026-10-27T10:00:00Z", 7, `{"primary":{"used_percent":8,"resets_at":"2026-10-28T10:00:00Z"}}`))
	r := findUsage(home, now, nil)[0]
	if modelTokens(r) != "null 7" || len(r.Limits) != 0 || text(r.LimitsUnknown) != noRecentData {
		t.Errorf("codex: %q %+v %q", modelTokens(r), r.Limits, text(r.LimitsUnknown))
	}

	saved := home + "/.cache/skein/agents/claude-rate-limits.json"
	put(t, saved, "{broken")
	if _, why := claudeLimits(home, now); text(why) != unreadable {
		t.Errorf("broken: %q", text(why))
	}
	os.Remove(saved)
	os.Mkdir(saved, 0o755)
	if _, why := claudeLimits(home, now); text(why) != unreadable {
		t.Errorf("a folder: %q", text(why))
	}
	os.Remove(saved)
	if _, why := claudeLimits(home, now); text(why) != notSetUp {
		t.Errorf("no file: %q", text(why))
	}
}
