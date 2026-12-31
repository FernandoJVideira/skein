package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"
)

// TestCleanStandIn is `claude` and `brain` for the other tests. On its own it does nothing.
func TestCleanStandIn(t *testing.T) {
	at := slices.Index(os.Args, "--")
	if os.Getenv("CLEAN_STANDIN") == "" || at < 0 {
		return
	}
	args := os.Args[at+1:]
	if args[0] == "claude" {
		os.Exit(standInClaude(args[1:]))
	}
	os.Exit(standInBrain(args[1:]))
}

func flag_(name string) (string, bool) {
	data, err := os.ReadFile(os.Getenv("BOX") + "/" + name)
	return string(data), err == nil
}

func standInClaude(args []string) int {
	if args[0] == "--version" {
		version, ok := flag_("version")
		if !ok {
			version = "2.1.358"
		}
		fmt.Println(version, "(Claude Code)")
		return 0
	}
	c, path, dry := claudeAt(os.Getenv("HOME")), args[1], len(args) > 2
	name := claudeName(path)
	var dirs []string
	if _, err := os.Stat(c.projects + "/" + name); err == nil {
		files, _ := filepath.Glob(c.projects + "/" + name + "/*.jsonl")
		for _, file := range files {
			history := c.fileHistory + "/" + strings.TrimSuffix(filepath.Base(file), ".jsonl")
			if _, err := os.Stat(history); err == nil {
				dirs = append(dirs, history)
			}
		}
		dirs = append(dirs, c.projects+"/"+name)
	}
	projects, _ := c.configProjects()
	entry, inConfig := projects[path]
	lines, _ := readHistory(c.history)
	var rest []byte
	prompts := 0
	for _, line := range lines {
		if line.Project == path {
			prompts++
		} else {
			rest = append(append(rest, line.raw...), '\n')
		}
	}
	if len(dirs) == 0 && !inConfig && prompts == 0 {
		fmt.Fprintf(os.Stderr, "No Claude Code project data found for %s under %s.\n", path, filepath.Dir(c.projects))
		return 1
	}
	if dry {
		// A session that comes and goes after this dry run.
		if grows, ok := flag_("grow"); ok && grows == path {
			defer func() {
				os.WriteFile(c.projects+"/"+name+"/late.jsonl", nil, 0o600)
				os.MkdirAll(c.fileHistory+"/late", 0o700)
			}()
		}
		if out, ok := flag_("dryrun"); ok {
			fmt.Print(out)
			return 0
		}
		fmt.Printf("\nPurge plan for %s:\n\n", path)
		n := 0
		item := func(kind, value, what string) {
			fmt.Printf("  %-7s %s\n           %s\n", kind+":", value, what)
			n++
		}
		for _, dir := range dirs {
			item("dir", "~"+strings.TrimPrefix(dir, c.home), "project transcripts (.jsonl)")
		}
		if inConfig {
			item("config", `projects["`+path+`"]`, "project entry in ~/.claude.json (trust, history, MCP servers)")
		}
		if prompts > 0 {
			item("filter", c.history, fmt.Sprintf("%d prompt(s) typed in this project", prompts))
		}
		fmt.Printf("\n\nPurging deletes data only on this computer, not anything stored by Anthropic.\n"+
			"Transcripts may stay for any git worktrees outside the project folder, even removed ones. Run `claude purge <path>` for each.\n"+
			"Dry run: %d item(s) would be deleted.\n", n)
		return 0
	}
	if _, ok := flag_("decline"); ok {
		fmt.Println("Stopped. Nothing was deleted.")
		return 1
	}
	if failing, ok := flag_("fail"); ok && failing == path {
		return 2
	}
	for _, dir := range dirs {
		os.RemoveAll(dir)
	}
	os.WriteFile(c.history, rest, 0o600)
	if inConfig {
		data, _ := os.ReadFile(c.config)
		os.WriteFile(c.config, bytes.Replace(data, []byte("\n    "+strconv.Quote(path)+": "+string(entry)+","), nil, 1), 0o600)
	}
	return 0
}

func standInBrain(args []string) int {
	vault, box := os.Getenv("BRAIN_DIR"), os.Getenv("BOX")
	answer := brainAnswer{SchemaVersion: 1, Vault: vault, Projects: []brainProject{}}
	say := func(outcome string) int {
		answer.Outcome = outcome
		out, _ := json.Marshal(answer)
		fmt.Println(string(out))
		return 0
	}
	load := func(id string) (brainProject, bool) {
		for _, parent := range []string{"/projects/", "/archive/projects/"} {
			data, err := os.ReadFile(vault + parent + id + "/project.yml")
			if err == nil {
				_, status, _ := strings.Cut(strings.TrimSpace(string(data)), "status: ")
				brief, _ := os.ReadFile(vault + parent + id + "/brief_updated")
				return brainProject{ID: id, Status: status, BriefUpdated: string(brief), Path: strings.Trim(parent, "/") + "/" + id}, true
			}
		}
		return brainProject{}, false
	}
	switch args[0] {
	case "help":
		if _, old := flag_("oldbrain"); old {
			fmt.Println("usage: brain save")
		} else {
			fmt.Println("usage: brain lifecycle <id> <change>")
		}
		return 0
	case "project":
		if _, off := flag_("nobrain"); off {
			return say("unavailable")
		}
		var ids []string
		switch {
		case args[1] == "--list":
			entries, _ := os.ReadDir(vault + "/projects")
			archived, _ := os.ReadDir(vault + "/archive/projects")
			for _, e := range append(entries, archived...) {
				ids = append(ids, e.Name())
			}
		case args[len(args)-2] == "--project":
			ids = []string{args[len(args)-1]}
		default:
			var folders map[string]string
			data, _ := os.ReadFile(box + "/folders.json")
			json.Unmarshal(data, &folders)
			ids = []string{folders[args[len(args)-1]]}
		}
		for _, id := range ids {
			if p, ok := load(id); ok && id != "" {
				answer.Projects = append(answer.Projects, p)
			}
		}
		if len(answer.Projects) == 0 {
			return say("none")
		}
		return say("found")
	case "lifecycle":
		os.WriteFile(box+"/proposal", []byte(args[1]+" "+args[2]), 0o600)
		answer.Proposal = "7f3a90c2"
		answer.Deletes = []string{"projects/" + args[1] + "/brief.md"}
		return say("proposed")
	case "save":
		if _, fail := flag_("savefail"); fail {
			answer.Reasons = []string{"a file changed"}
			return say("refused")
		}
		if cwd, ok := flag_("wake"); ok {
			os.MkdirAll(os.Getenv("HOME")+"/.claude/sessions", 0o700)
			os.WriteFile(os.Getenv("HOME")+"/.claude/sessions/1.json", fmt.Appendf(nil, `{"pid":%d,"cwd":%q}`, os.Getppid(), cwd), 0o600)
		}
		if warning, ok := flag_("warn"); ok {
			answer.Warnings = []string{warning + " on save"}
		}
		proposal, _ := flag_("proposal")
		id, change, _ := strings.Cut(proposal, " ")
		dir := vault + "/projects/" + id
		os.CopyFS(box+"/bak", os.DirFS(dir))
		switch change {
		case "delete":
			os.RemoveAll(dir)
		case "archive":
			os.MkdirAll(vault+"/archive/projects", 0o700)
			os.Rename(dir, vault+"/archive/projects/"+id)
			os.WriteFile(vault+"/archive/projects/"+id+"/project.yml", []byte("status: archived\n"), 0o600)
		default:
			os.WriteFile(dir+"/project.yml", []byte("status: "+change+"\n"), 0o600)
		}
		return say("saved")
	case "undo":
		proposal, _ := flag_("proposal")
		id, _, _ := strings.Cut(proposal, " ")
		if _, conflict := flag_("conflict"); conflict {
			answer.Reasons = []string{"INDEX.md was changed since"}
			return say("refused")
		}
		if _, err := os.Stat(box + "/bak"); err != nil {
			return say("refused")
		}
		os.RemoveAll(vault + "/archive/projects/" + id)
		os.RemoveAll(vault + "/projects/" + id)
		os.CopyFS(vault+"/projects/"+id, os.DirFS(box+"/bak"))
		os.RemoveAll(box + "/bak")
		if warning, ok := flag_("warn"); ok {
			answer.Warnings = []string{warning + " on undo"}
		}
		return say("undone")
	case "forget":
		return say("forgotten")
	}
	return 64
}

type cleanBox struct {
	box
	claude               claudeFiles
	vault, state         string
	velox, api, veloxCli string
}

const account = "someone@example.com"

func newCleanBox(t *testing.T) cleanBox {
	b := cleanBox{box: newBox(t)}
	b.claude = claudeAt(b.home)
	b.vault, b.state = b.root+"/vault", b.root+"/state"
	b.velox, b.veloxCli = b.home+"/code/velox", b.home+"/code/velox-cli"
	b.api = b.velox + "/api"
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("CLEAN_STANDIN", "1")
	t.Setenv("TESTBIN", self)
	t.Setenv("BRAIN_DIR", b.vault)
	t.Setenv("XDG_STATE_HOME", b.state)
	t.Setenv("CLAUDE_CONFIG_DIR", "")
	for _, name := range []string{"claude", "brain"} {
		b.program(name, `exec "$TESTBIN" -test.run='^TestCleanStandIn$' -- `+name+` "$@"`)
	}
	oldTerminal := isTerminal
	isTerminal = func() bool { return true }
	t.Cleanup(func() { isTerminal = oldTerminal })

	for _, id := range []string{"velox", "velox-cli"} {
		b.write(b.vault+"/projects/"+id+"/project.yml", "status: active\n")
		b.write(b.vault+"/projects/"+id+"/memory/note.md", "a note of "+id+"\n")
	}
	var config, history strings.Builder
	config.WriteString(`{` + "\n" + `  "oauthAccount": {"emailAddress": "` + account + `"},` + "\n" + `  "big": 12345678901234567890,` + "\n" + `  "projects": {`)
	for i, path := range []string{b.velox, b.api, b.veloxCli} {
		os.MkdirAll(path, 0o755)
		session := fmt.Sprintf("session-%d", i)
		dir := b.claude.projects + "/" + claudeName(path)
		b.write(dir+"/"+session+".jsonl", `{"type":"x"}`+"\n"+`{"cwd":`+strconv.Quote(path)+`,"text":"secret words"}`+"\n")
		b.write(b.claude.fileHistory+"/"+session+"/a@v1", "old text "+session)
		fmt.Fprintf(&config, "\n    %q: {\"n\": %d, \"large\": 98765432109876543210},", path, i)
		fmt.Fprintf(&history, `{"display":"secret words","project":%q,"sessionId":%q,"timestamp":%d}`+"\n", path, session, 10+i)
	}
	fmt.Fprintf(&history, `{"project":%q,"timestamp":99}`+"\n", b.home+"/code/other")
	config.WriteString("\n    \"/last\": {}\n  }\n}\n")
	b.write(b.claude.config, config.String())
	b.write(b.claude.history, history.String())
	b.link(b.vault+"/projects/velox/memory", b.claude.projects+"/"+claudeName(b.velox)+"/memory")
	b.link(b.vault+"/projects/velox-cli/memory", b.claude.projects+"/"+claudeName(b.veloxCli)+"/memory")
	folders, _ := json.Marshal(map[string]string{b.velox: "velox", b.api: "velox", b.veloxCli: "velox-cli"})
	b.write(b.root+"/folders.json", string(folders))
	return b
}

// clean runs the command with these lines typed at a pipe, which a child leaves alone.
func (b cleanBox) clean(answers string, args ...string) (int, string) {
	b.t.Helper()
	read, write, err := os.Pipe()
	if err != nil {
		b.t.Fatal(err)
	}
	defer read.Close()
	write.WriteString(answers)
	write.Close()
	input = read
	var out bytes.Buffer
	code := run(append([]string{"clean"}, args...), &out, &out)
	return code, out.String()
}

// snapshot is every file and link of the home and the vault.
func (b cleanBox) snapshot() map[string]string {
	files := map[string]string{}
	for _, root := range []string{b.home + "/.claude", b.home + "/.claude.json", b.home + "/code", b.vault} {
		filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
			if err != nil || d.IsDir() {
				return nil
			}
			if target, err := os.Readlink(path); err == nil {
				files[path] = "-> " + target
				return nil
			}
			files[path] = b.read(path)
			return nil
		})
	}
	return files
}

func (b cleanBox) unchanged(before map[string]string) {
	b.t.Helper()
	after := b.snapshot()
	if maps.Equal(before, after) {
		return
	}
	for path := range before {
		if before[path] != after[path] {
			b.t.Errorf("changed: %s\n%q\n%q", path, before[path], after[path])
		}
	}
	for path := range after {
		if _, ok := before[path]; !ok {
			b.t.Errorf("new: %s", path)
		}
	}
}

func (b cleanBox) id() string {
	entries, _ := os.ReadDir(b.state + "/skein/clean")
	if len(entries) != 1 {
		b.t.Fatalf("%d backups", len(entries))
	}
	return entries[0].Name()
}

func want(t *testing.T, out string, texts ...string) {
	t.Helper()
	for _, text := range texts {
		if !strings.Contains(out, text) {
			t.Errorf("missing %q in:\n%s", text, out)
		}
	}
}

func TestCleanReport(t *testing.T) {
	b := newCleanBox(t)
	b.write(b.home+"/.codex/config.toml", `[projects."`+b.home+`/code/gone"]`+"\n"+`[projects."`+b.home+`/code/codex"]`+"\n")
	os.MkdirAll(b.home+"/code/codex", 0o755)
	for id, status := range map[string]string{"rested": "dormant", "shelved": "archived", "briefed": "active"} {
		b.write(b.vault+"/projects/"+id+"/project.yml", "status: "+status+"\n")
		b.write(b.vault+"/projects/"+id+"/brief_updated", time.Now().Format("2006-01-02"))
	}
	old := b.home + "/code/old"
	os.MkdirAll(old, 0o755)
	transcript := b.claude.projects + "/" + claudeName(old) + "/s.jsonl"
	b.write(transcript, `{"cwd":`+strconv.Quote(old)+`}`+"\n")
	long := time.Now().Add(-2 * recent)
	os.Chtimes(transcript, long, long)
	for _, name := range []string{"-private-var-folders-zz-T", "-private-tmp", "-private-tmpx"} {
		b.write(b.claude.projects+"/"+name+"/memory/m.md", "x")
	}
	before := b.snapshot()
	code, out := b.clean("", []string{}...)
	if code != 0 {
		t.Fatal(out)
	}
	want(t, out, "velox\n", "velox-cli\n", b.api+" (exists)", "Claude sessions: 2", "registered with Codex", "orphaned-config",
		"active", "recommended:", "Merged or renamed", "Total size", "System temporary folders: 2", "-private-tmpx (path unknown)")
	for title, texts := range map[string][]string{
		"rested":               {"unknown, confidence low", "keep it as it is"},
		"shelved":              {"unknown, confidence low", "keep it as it is"},
		"briefed":              {"active, confidence high"},
		old:                    {"dormant-candidate", "keep it, or delete its history"},
		b.home + "/code/codex": {"dormant-candidate", "recommended: keep\n"},
	} {
		_, entry, _ := strings.Cut("\n"+out, "\n"+title+"\n")
		entry, _, _ = strings.Cut(entry, "\n\n")
		want(t, entry+"\n", texts...)
	}
	if strings.Contains(out, "secret") || strings.Contains(out, account) || strings.Contains(b.read(b.log), "purge") {
		t.Error(out)
	}
	b.unchanged(before)
	if _, err := os.Stat(b.state); err == nil {
		t.Error("the report wrote state")
	}

	b.write(b.root+"/oldbrain", "")
	_, out = b.clean("")
	want(t, out, "no lifecycle command")
}

func TestCleanStops(t *testing.T) {
	for name, test := range map[string]struct {
		set     func(b cleanBox)
		answers string
		want    string
	}{
		"no terminal": {func(b cleanBox) { isTerminal = func() bool { return false } }, "", "needs a terminal"},
		"running session in a subfolder": {func(b cleanBox) {
			b.write(b.claude.sessions+"/1.json", fmt.Sprintf(`{"pid":%d,"cwd":%q}`, os.Getpid(), b.api+"/deep"))
		}, "", "session is running"},
		"unknown kind": {func(b cleanBox) {
			b.write(b.root+"/dryrun", "Purge plan for x:\n\n  cloud:  x\n      y\n\nDry run: 1 item(s) would be deleted.\n")
		}, "\ndelete\n", "unknown kind"},
		"wrong count": {func(b cleanBox) {
			b.write(b.root+"/dryrun", "Purge plan for x:\n\n  config:  projects[\"x\"]\n      y\n\nDry run: 2 item(s) would be deleted.\n")
		}, "\ndelete\n", "counts 2 items"},
		"outside": {func(b cleanBox) {
			b.write(b.root+"/dryrun", "Purge plan for x:\n\n  dir:  "+b.vault+"\n      y\n\nDry run: 1 item(s) would be deleted.\n")
		}, "\ndelete\n", "not one of Claude's own"},
		"another project's folder": {func(b cleanBox) {
			b.write(b.root+"/dryrun", "Purge plan for x:\n\n  dir:  "+b.claude.projects+"/"+claudeName(b.veloxCli)+
				"\n      y\n\nDry run: 1 item(s) would be deleted.\n")
		}, "\ndelete\n", "not this project's"},
		"version": {func(b cleanBox) { b.write(b.root+"/version", "2.2.0") }, "\ndelete\n", "tested series"},
		"real memory": {func(b cleanBox) {
			b.write(b.claude.projects+"/"+claudeName(b.api)+"/memory/m.md", "kept")
		}, "\ndelete\n", "is a folder and not a link"},
		"config dir":  {func(b cleanBox) { b.t.Setenv("CLAUDE_CONFIG_DIR", b.root+"/other") }, "", "CLAUDE_CONFIG_DIR"},
		"nonsense":    {func(b cleanBox) {}, "purge\n", "not one of these"},
		"no such one": {func(b cleanBox) { b.write(b.root+"/nobrain", "") }, "", "no project or folder"},
	} {
		t.Run(name, func(t *testing.T) {
			b := newCleanBox(t)
			test.set(b)
			before := b.snapshot()
			code, out := b.clean(test.answers, "velox")
			if code == 0 {
				t.Error("exit 0")
			}
			want(t, out, test.want)
			b.unchanged(before)
			if entries, _ := os.ReadDir(b.state + "/skein/clean"); len(entries) != 0 {
				t.Error("a backup was made")
			}
		})
	}
}

func TestCleanDeclined(t *testing.T) {
	for name, answers := range map[string]string{
		"end of input": "", "empty answers": "\n\n", "keep": "keep\nkeep\n", "no to the plan": "delete\ndelete\nn\n",
	} {
		t.Run(name, func(t *testing.T) {
			b := newCleanBox(t)
			before := b.snapshot()
			code, out := b.clean(answers, "velox")
			want(t, out, "Nothing was changed")
			if code != 0 || strings.Contains(b.read(b.log), "brain save") {
				t.Errorf("code %d: %s", code, out)
			}
			b.unchanged(before)
		})
	}
	t.Run("no to claude", func(t *testing.T) {
		b := newCleanBox(t)
		b.write(b.root+"/decline", "")
		before := b.snapshot()
		code, out := b.clean("delete\ndelete\ny\n", "velox")
		want(t, out, "Stopped. Nothing was recorded as done.", "--undo "+b.id())
		if code != 1 || strings.Contains(b.read(b.log), "brain save") {
			t.Errorf("code %d: %s", code, out)
		}
		b.unchanged(before)
		if code, out = b.clean("", "--undo", b.id()); code != 0 {
			t.Error(out)
		}
		b.unchanged(before)
	})
}

func TestCleanAndUndo(t *testing.T) {
	b := newCleanBox(t)
	before := b.snapshot()
	code, out := b.clean("delete\ndelete\ny\n\n", "velox")
	if code != 0 {
		t.Fatal(out)
	}
	want(t, out, "deletes projects/velox/brief.md", "Dry run:", "Done:", "Undo: skein-core clean --undo "+b.id())
	after := b.snapshot()
	for path, content := range before {
		gone := strings.Contains(path, "session-0") || strings.Contains(path, "session-1") ||
			strings.Contains(path, "/"+claudeName(b.velox)+"/") || strings.Contains(path, "/"+claudeName(b.api)+"/") ||
			strings.HasPrefix(path, b.vault+"/projects/velox/")
		if _, there := after[path]; gone && there {
			t.Errorf("still there: %s", path)
		}
		if !gone && path != b.claude.config && path != b.claude.history && after[path] != content {
			t.Errorf("another project's file changed: %s", path)
		}
	}

	backup := b.state + "/skein/clean/" + b.id()
	filepath.WalkDir(backup, func(path string, d fs.DirEntry, err error) error {
		info, _ := d.Info()
		if d.IsDir() && info.Mode().Perm() != 0o700 {
			t.Errorf("%s has mode %v", path, info.Mode())
		}
		if d.Type().IsRegular() && strings.Contains(b.read(path), account) {
			t.Errorf("account data in %s", path)
		}
		return nil
	})
	if strings.Contains(out, account) || strings.Contains(b.read(backup+"/history.jsonl"), "code/other") ||
		strings.Contains(b.read(backup+"/history.jsonl"), b.veloxCli) {
		t.Error("the backup or the output holds more than the project's own")
	}

	_, listed := b.clean("", "--undo")
	want(t, listed, b.id(), "velox")
	if code, out = b.clean("", "--undo", b.id()); code != 0 {
		t.Fatal(out)
	}
	b.unchanged(before)
	// A second run adds nothing, and leaves what has changed since.
	changed := b.claude.projects + "/" + claudeName(b.velox) + "/session-0.jsonl"
	os.Remove(changed)
	b.write(changed, "newer")
	if _, out = b.clean("", "--undo", b.id()); b.read(changed) != "newer" {
		t.Error("overwritten")
	}
	want(t, out, "Left alone", changed)

	if _, out = b.clean("\n", "--forget", b.id()); !strings.Contains(out, "Nothing was deleted") {
		t.Error(out)
	}
	if code, out = b.clean("y\n", "--forget", b.id()); code != 0 || !strings.Contains(b.read(b.log), "brain forget") {
		t.Error(out)
	}
	if code, _ = b.clean("", "--undo", "../x"); code == 0 {
		t.Error("an id like a path is used")
	}
}

func TestCleanFailsHalfway(t *testing.T) {
	for name, set := range map[string]func(b cleanBox){
		"purge": func(b cleanBox) { b.write(b.root+"/fail", b.api) },
		"save":  func(b cleanBox) { b.write(b.root+"/savefail", "") },
	} {
		t.Run(name, func(t *testing.T) {
			b := newCleanBox(t)
			set(b)
			before := b.snapshot()
			code, out := b.clean("archive\ndelete\ny\n", b.velox)
			want(t, out, "Done so far: Claude's history of "+b.velox, "--undo "+b.id())
			if code != 1 {
				t.Error(out)
			}
			// A running session of any project stops undo.
			session := b.claude.sessions + "/1.json"
			b.write(session, fmt.Sprintf(`{"pid":%d,"cwd":"/elsewhere"}`, os.Getpid()))
			if code, _ := b.clean("", "--undo", b.id()); code == 0 {
				t.Error("undo ran beside a session")
			}
			os.Remove(session)
			if code, out := b.clean("", "--undo", b.id()); code != 0 {
				t.Error(out)
			}
			b.unchanged(before)
		})
	}
}

func TestCleanUndoRefusedByBrain(t *testing.T) {
	b := newCleanBox(t)
	before := b.snapshot()
	if code, out := b.clean("delete\ndelete\ny\n\n", "velox"); code != 0 {
		t.Fatal(out)
	}
	b.write(b.root+"/conflict", "")
	code, out := b.clean("", "--undo", b.id())
	want(t, out, "brain did not undo: refused: INDEX.md was changed since", "--undo "+b.id())
	if _, err := os.Stat(b.claude.projects + "/" + claudeName(b.api)); code != 1 || err != nil {
		t.Error("the history is not back", code, err)
	}
	os.Remove(b.root + "/conflict")
	if code, out := b.clean("", "--undo", b.id()); code != 0 || strings.Contains(out, "Left alone") {
		t.Fatal(out)
	}
	b.unchanged(before)
}

func TestCleanKeepsNotes(t *testing.T) {
	b := newCleanBox(t)
	b.write(b.root+"/nobrain", "")
	code, out := b.clean("delete\ny\n\n", b.velox)
	if code != 0 {
		t.Fatal(out)
	}
	want(t, out, "there is no readable Brain", "Done:")
	if _, err := os.Stat(b.vault + "/projects/velox/memory/note.md"); err != nil {
		t.Error(err)
	}
	if _, err := os.Stat(b.claude.projects + "/" + claudeName(b.api)); err != nil {
		t.Error("without the Brain, a subfolder is its own entry")
	}
}

func TestCleanRealMemory(t *testing.T) {
	b := newCleanBox(t)
	memory := b.claude.projects + "/" + claudeName(b.api) + "/memory/m.md"
	b.write(memory, "remembered")
	before := b.snapshot()
	if code, out := b.clean("delete\n\ny\n\n", "velox"); code != 0 {
		t.Fatal(out)
	}
	if _, err := os.Stat(memory); err == nil {
		t.Error("the memory folder stays")
	}
	if code, out := b.clean("", "--undo", b.id()); code != 0 {
		t.Fatal(out)
	}
	b.unchanged(before)
}

func (b cleanBox) memoryFolder(path string) string {
	file := b.claude.projects + "/" + claudeName(path) + "/memory/m.md"
	b.write(file, "remembered")
	return file
}

func TestCleanSharedNameMemory(t *testing.T) {
	b := newCleanBox(t)
	b.memoryFolder(b.api)
	b.write(b.home+"/.codex/config.toml", `[projects."`+b.velox+`.api"]`+"\n")
	before := b.snapshot()
	code, out := b.clean("delete\n\ny\n", "velox")
	want(t, out, "more than one path")
	if code != 1 {
		t.Error(out)
	}
	b.unchanged(before)
}

func TestCleanStalePlan(t *testing.T) {
	b := newCleanBox(t)
	b.write(b.root+"/grow", b.velox)
	code, out := b.clean("\ndelete\ny\n", "velox")
	want(t, out, "something changed since the plan was shown; run it again. Nothing was changed")
	entries, _ := os.ReadDir(b.state + "/skein/clean")
	if _, err := os.Stat(b.claude.fileHistory + "/session-0"); code != 1 || err != nil || len(entries) != 0 {
		t.Error(code, err, len(entries))
	}
}

func TestCleanSessionBeforeMemoryGoes(t *testing.T) {
	b := newCleanBox(t)
	memory := b.memoryFolder(b.api)
	b.write(b.root+"/wake", b.api)
	code, out := b.clean("delete\n\ny\n", "velox")
	want(t, out, "a Claude session is now running", "--undo")
	if _, err := os.Stat(memory); code != 1 || err != nil {
		t.Error(code, err, out)
	}
}

func TestCleanOwnMemoryWithoutBrain(t *testing.T) {
	for _, flag := range []string{"nobrain", "oldbrain"} {
		t.Run(flag, func(t *testing.T) {
			b := newCleanBox(t)
			memory := b.memoryFolder(b.api)
			b.write(b.root+"/"+flag, "")
			what := "velox"
			if flag == "nobrain" {
				what = b.api
			}
			code, out := b.clean("delete\n\ny\n\n", what)
			want(t, out, "Claude's own memory folder here, not any Brain records: keep, delete?", "Done:")
			if _, err := os.Stat(memory); code != 0 || err == nil {
				t.Error(code, out)
			}
			if _, err := os.Readlink(b.claude.projects + "/" + claudeName(b.velox) + "/memory"); err != nil {
				t.Error("a link into the vault is gone", err)
			}
			if strings.Contains(b.read(b.log), "brain lifecycle") {
				t.Error(b.read(b.log))
			}
		})
	}
}

func TestCleanUndoKeepsOtherEntry(t *testing.T) {
	b := newCleanBox(t)
	if code, out := b.clean("\ndelete\ny\n\n", "velox"); code != 0 {
		t.Fatal(out)
	}
	config := strings.Replace(b.read(b.claude.config), `"projects": {`, `"projects": {`+"\n    "+strconv.Quote(b.velox)+`: {"newer":"value"},`, 1)
	b.write(b.claude.config, config)
	code, out := b.clean("", "--undo", b.id())
	want(t, out, "Left alone", "the entry of "+b.velox, b.state+"/skein/clean/"+b.id()+"/entry-")
	if code != 0 || strings.Contains(out, "newer") || strings.Contains(out, "98765") || !strings.Contains(b.read(b.claude.config), `"newer"`) {
		t.Error(code, out)
	}
}

func TestCleanEmptyArgument(t *testing.T) {
	b := newCleanBox(t)
	if code, out := b.clean("\ndelete\ny\n", ""); code != exitUsage {
		t.Error(code, out)
	}
}

func TestCleanLinkedID(t *testing.T) {
	c := &cleaner{vault: "/v", projects: []brainProject{{ID: "real", Path: "projects/dir"}, {ID: "old", Path: "archive/projects/gone"}}}
	for target, id := range map[string]string{
		"/v/projects/dir/memory": "real", "/v/projects/gone/memory": "old", "/v/archive/projects/gone/memory": "old",
		"/v/projects/real/memory": "", "/elsewhere/projects/dir/memory": "",
	} {
		if got := c.linkedID(target); got != id {
			t.Errorf("%s: %q, want %q", target, got, id)
		}
	}
}

func TestCleanBrainWarnings(t *testing.T) {
	b := newCleanBox(t)
	b.write(b.root+"/warn", "INDEX.md left alone")
	_, out := b.clean("delete\n\ny\n\n", "velox")
	want(t, out, "brain warns: INDEX.md left alone on save")
	_, out = b.clean("", "--undo", b.id())
	want(t, out, "brain warns: INDEX.md left alone on undo")
}

func TestCleanUnfinishedAnswer(t *testing.T) {
	b := newCleanBox(t)
	before := b.snapshot()
	_, out := b.clean("delete\ndelete", "velox")
	want(t, out, "deletes projects/velox/brief.md")
	if strings.Contains(out, "Dry run:") {
		t.Error("an answer without its end counts")
	}
	b.unchanged(before)
}
