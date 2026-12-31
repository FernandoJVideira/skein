package main

import (
	"bytes"
	"cmp"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"syscall"
	"time"

	"skein-core/contract"
)

// Why something is not known. Records carry these codes and never an error's text, which may hold
// paths or log content.
const (
	notSetUp      = "not_set_up"
	noRecentData  = "no_recent_data"
	unsupported   = "unsupported"
	unreadable    = "unreadable"
	sqlite3Absent = "sqlite3_missing"
)

const usageDays = 7

type usageSource struct {
	id, name string
	// folder is where the agent keeps its data. The agent is listed only when it is there.
	folder func(home string) string
	read   func(home, folder string, t *tally, record *contract.AgentUsage)
}

// usageSources are the agents whose own files tell what they used.
var usageSources = []usageSource{
	{"claude", "Claude Code", inHome(".claude", "projects"), readClaude},
	{"codex", "Codex", inHome(".codex", "sessions"), readCodex},
	{"opencode", "OpenCode", func(home string) string {
		return filepath.Join(xdg("XDG_DATA_HOME", home, ".local", "share"), "opencode")
	}, readOpenCode},
	{"gemini", "Gemini CLI", inHome(".gemini", "tmp"), readGemini},
}

func inHome(path ...string) func(string) string {
	return func(home string) string { return filepath.Join(home, filepath.Join(path...)) }
}

func xdg(name, home string, fallback ...string) string {
	if dir := os.Getenv(name); filepath.IsAbs(dir) {
		return dir
	}
	return filepath.Join(home, filepath.Join(fallback...))
}

func runUsage(args []string, stdout, stderr io.Writer) int {
	flags := flag.NewFlagSet("usage", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	asJSON := flags.Bool("json", false, "")
	if err := flags.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			fmt.Fprint(stdout, usage)
			return 0
		}
		fmt.Fprint(stderr, usage)
		return exitUsage
	}
	for _, name := range flags.Args() {
		if !slices.ContainsFunc(usageSources, func(s usageSource) bool { return s.id == name }) {
			fmt.Fprint(stderr, usage)
			return exitUsage
		}
	}
	home, err := os.UserHomeDir()
	if err != nil {
		fmt.Fprintln(stderr, "skein-core: no home folder")
		return 1
	}

	records := findUsage(home, time.Now(), flags.Args())
	if *asJSON {
		code := 0
		list := []json.RawMessage{}
		for _, record := range records {
			data, err := contract.Write(record)
			if err != nil {
				fmt.Fprintln(stderr, "skein-core:", err)
				code = exitPartial
				continue
			}
			list = append(list, data)
		}
		out, _ := json.MarshalIndent(list, "", "  ")
		fmt.Fprintf(stdout, "%s\n", out)
		return code
	}
	printUsage(stdout, records)
	return 0
}

func printUsage(out io.Writer, records []contract.AgentUsage) {
	if len(records) == 0 {
		fmt.Fprintln(out, "no agent usage found")
	}
	for _, r := range records {
		plan := ""
		if r.Plan != nil {
			plan = ", " + *r.Plan
		}
		fmt.Fprintf(out, "%s (%s)%s\n", r.ID, r.Name, plan)
		if r.Days == nil {
			fmt.Fprintf(out, "  usage unknown: %s\n", *r.UsageUnknown)
		} else {
			var total int64
			for _, day := range r.Days {
				total += day.Tokens
			}
			fmt.Fprintf(out, "  %d tokens today, %d in %d days\n", r.Days[len(r.Days)-1].Tokens, total, usageDays)
		}
		if r.LimitsUnknown != nil {
			fmt.Fprintf(out, "  limits unknown: %s\n", *r.LimitsUnknown)
		}
		for _, limit := range r.Limits {
			window := "limit"
			if limit.WindowMinutes != nil {
				window = windowName(*limit.WindowMinutes)
			}
			fmt.Fprintf(out, "  %s: %.0f%% used, resets %s\n", window, limit.UsedPercent,
				time.Unix(limit.ResetsAt, 0).Format("2006-01-02 15:04"))
		}
	}
}

// windowName says a limit's window in the largest unit that holds it whole.
func windowName(minutes int64) string {
	switch {
	case minutes%(24*60) == 0:
		return fmt.Sprintf("%d day limit", minutes/(24*60))
	case minutes%60 == 0:
		return fmt.Sprintf("%d hour limit", minutes/60)
	}
	return fmt.Sprintf("%d minute limit", minutes)
}

// findUsage reads the files of the agents named, or of all of them. The days are those of now's zone.
func findUsage(home string, now time.Time, wanted []string) []contract.AgentUsage {
	records := []contract.AgentUsage{}
	for _, source := range usageSources {
		folder := source.folder(home)
		if info, err := os.Stat(folder); len(wanted) > 0 && !slices.Contains(wanted, source.id) || err != nil || !info.IsDir() {
			continue
		}
		record := contract.AgentUsage{SchemaVersion: contract.Version, ID: source.id, Name: source.name,
			Limits: []contract.UsageLimit{}}
		t := newTally(now)
		func() {
			// A log nobody expected must not hide the other agents
			defer func() {
				if recover() != nil {
					t.unknown = unreadable
				}
			}()
			source.read(home, folder, t, &record)
		}()
		t.fill(&record)
		if len(record.Limits) == 0 && record.LimitsUnknown == nil {
			record.LimitsUnknown = ptr(noRecentData)
		}
		records = append(records, record)
	}
	return records
}

func ptr[T any](v T) *T { return &v }

// tally sums one agent's tokens by local day and by model.
type tally struct {
	now time.Time
	// starts are the first moments of each day, and of tomorrow. Calendar dates, since a day with a
	// change of the clocks does not have 24 hours.
	starts  [usageDays + 1]time.Time
	days    [usageDays]int64
	models  map[string]int64
	failed  bool // some data could not be read
	unknown string
}

func newTally(now time.Time) *tally {
	t := &tally{now: now, models: map[string]int64{}}
	year, month, day := now.Date()
	for i := range t.starts {
		// Searched for, since a change of the clocks can skip midnight or repeat it
		utc := time.Date(year, month, day-usageDays+1+i, 0, 0, 0, 0, time.UTC)
		from, date := utc.Add(-15*time.Hour), utc.Format(time.DateOnly)
		t.starts[i] = from.Add(time.Duration(sort.Search(40*60*60, func(s int) bool {
			return from.Add(time.Duration(s)*time.Second).In(now.Location()).Format(time.DateOnly) >= date
		})) * time.Second).In(now.Location())
	}
	return t
}

// add counts tokens used at a moment. Without a model's name, pass "".
func (t *tally) add(at time.Time, model string, tokens int64) {
	if tokens <= 0 || at.Before(t.starts[0]) {
		return
	}
	for i := range usageDays {
		if at.Before(t.starts[i+1]) {
			t.days[i] += tokens
			break
		}
	}
	t.models[model] += tokens
}

func (t *tally) fill(record *contract.AgentUsage) {
	if t.unknown == "" && t.failed && len(t.models) == 0 {
		t.unknown = unreadable
	}
	if t.unknown != "" {
		record.UsageUnknown = &t.unknown
		return
	}
	for i, tokens := range t.days {
		record.Days = append(record.Days, contract.DayTokens{Date: t.starts[i].Format(time.DateOnly), Tokens: tokens})
	}
	record.Models = []contract.ModelTokens{}
	for name, tokens := range t.models {
		model := contract.ModelTokens{Tokens: tokens}
		if name != "" {
			model.Name = &name
		}
		record.Models = append(record.Models, model)
	}
	slices.SortFunc(record.Models, func(a, b contract.ModelTokens) int {
		text := func(name *string) string {
			if name == nil {
				return ""
			}
			return *name
		}
		return cmp.Or(cmp.Compare(b.Tokens, a.Tokens), strings.Compare(text(a.Name), text(b.Name)))
	})
}

// entries lists a folder without the hidden files.
func entries(dir string) ([]fs.DirEntry, error) {
	list, err := os.ReadDir(dir)
	return slices.DeleteFunc(list, func(e fs.DirEntry) bool { return strings.HasPrefix(e.Name(), ".") }), err
}

// check remembers that data could not be read. What has gone since it was listed is no failure, nor is a
// file where a folder of chats or messages could have been.
func (t *tally) check(err error) {
	if err != nil && !errors.Is(err, fs.ErrNotExist) && !errors.Is(err, syscall.ENOTDIR) {
		t.failed = true
	}
}

// recent reports whether path is a file that changed within the days that are counted.
func (t *tally) recent(path string) bool {
	info, err := os.Stat(path)
	t.check(err)
	return err == nil && info.Mode().IsRegular() && !info.ModTime().Before(t.starts[0])
}

func (t *tally) open(path string) *os.File {
	file, err := os.Open(path)
	t.check(err)
	return file
}

// walk calls fn for each recent file below dir whose name fits, in the order of the names. It follows
// links to folders, to a depth that ends a circle of them.
func (t *tally) walk(dir string, depth int, fits func(name string) bool, fn func(path string)) {
	list, err := entries(dir)
	if err != nil {
		if depth == 0 {
			t.unknown = unreadable
		}
		t.check(err)
		return
	}
	for _, entry := range list {
		path := filepath.Join(dir, entry.Name())
		isDir := entry.IsDir()
		if entry.Type()&fs.ModeSymlink != 0 {
			info, err := os.Stat(path)
			isDir = err == nil && info.IsDir()
		}
		switch {
		case isDir && depth < 8:
			t.walk(path, depth+1, fits, fn)
		case !isDir && fits(entry.Name()) && t.recent(path):
			fn(path)
		}
	}
}

// lines reads logs that can be larger than memory should hold, with lines of tens of megabytes.
type lines struct{ buf []byte }

// with calls fn for each line of r that holds one of the marks, and returns why r could not be read. Only those lines are looked at closely:
// most of a log is conversation, and searching the whole buffer is far cheaper than splitting it.
func (l *lines) with(r io.Reader, fn func(line []byte), marks ...string) error {
	if l.buf == nil {
		l.buf = make([]byte, 256<<10)
	}
	filled := 0
	for {
		if filled == len(l.buf) {
			l.buf = append(l.buf, make([]byte, len(l.buf))...)
		}
		n, err := r.Read(l.buf[filled:])
		last := bytes.LastIndexByte(l.buf[filled:filled+n], '\n')
		end := filled + last + 1
		filled += n
		if last >= 0 {
			marked(l.buf[:end], fn, marks)
			filled = copy(l.buf, l.buf[end:filled])
		}
		if err != nil {
			// The last line of a log that is being written may be cut: it then fails to decode
			marked(l.buf[:filled], fn, marks)
			if err == io.EOF {
				return nil
			}
			return err
		}
	}
}

func marked(block []byte, fn func([]byte), marks []string) {
	next := make([]int, len(marks)) // where each mark is found next
	find := func(i, from int) {
		if at := bytes.Index(block[from:], []byte(marks[i])); at >= 0 {
			next[i] = from + at
		} else {
			next[i] = len(block)
		}
	}
	for i := range marks {
		find(i, 0)
	}
	for {
		at := slices.Min(next)
		if at == len(block) {
			return
		}
		start := bytes.LastIndexByte(block[:at], '\n') + 1
		end := len(block)
		if n := bytes.IndexByte(block[at:], '\n'); n >= 0 {
			end = at + n
		}
		fn(block[start:end])
		for i := range next {
			if next[i] < end {
				find(i, end)
			}
		}
	}
}
