// `skein-core clean` reports what agents left of every project, and cleans up one project at a time, with a backup.
package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"syscall"
	"time"
)

// Variables for the tests.
var (
	cleanTimeout = time.Minute
	isTerminal   = func() bool {
		file, ok := input.(*os.File)
		if !ok {
			return false
		}
		in, err := file.Stat()
		null, nullErr := os.Stat(os.DevNull)
		return err == nil && nullErr == nil && in.Mode()&fs.ModeCharDevice != 0 && !os.SameFile(in, null)
	}
)

// recent is how long after the last session, commit or brief update a project counts as active.
const recent = 90 * 24 * time.Hour

type brainProject struct {
	ID           string `json:"id"`
	Status       string `json:"status"`
	BriefUpdated string `json:"brief_updated"`
	Path         string `json:"path"` // of its folder in the vault, which need not be named like the id
}

type brainAnswer struct {
	SchemaVersion int            `json:"schema_version"`
	Outcome       string         `json:"outcome"`
	Vault         string         `json:"vault"`
	Projects      []brainProject `json:"projects"`
	Proposal      string         `json:"proposal"`
	Edits         []struct {
		Path, Diff string
	} `json:"edits"`
	Moves []struct {
		From, To string
	} `json:"moves"`
	Deletes  []string `json:"deletes"`
	Mentions []struct {
		Path string
		Line int
		Text string
	} `json:"mentions"`
	Warnings []string `json:"warnings"`
	Reasons  []string `json:"reasons"`
}

func askBrain(args ...string) (brainAnswer, error) {
	var answer brainAnswer
	ctx, cancel := context.WithTimeout(context.Background(), cleanTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, "brain", args...)
	cmd.WaitDelay = time.Second
	cmd.Dir = os.TempDir()
	out, err := cmd.Output() // the exit code only repeats the outcome
	if json.Unmarshal(out, &answer) != nil || answer.SchemaVersion != 1 {
		return answer, fmt.Errorf("brain %s gave no usable answer: %v", args[0], err)
	}
	return answer, nil
}

func (a brainAnswer) why() string {
	return strings.Join(append([]string{a.Outcome}, a.Reasons...), ": ")
}

// cleanEntry is one project: of the Brain when id is set, and one folder otherwise.
type cleanEntry struct {
	id        string
	project   brainProject
	ambiguous bool
	folders   []*claudeFolder
}

type cleaner struct {
	manager
	claude claudeFiles
	state  string
	vault  string
	// noNotes says why the Brain's records cannot be changed, and is "" when they can.
	noNotes  string
	projects []brainProject
}

func runClean(args []string, stdout, stderr io.Writer) int {
	m := manager{stdout, stderr}
	if slices.Contains(args, "-h") || slices.Contains(args, "--help") {
		fmt.Fprint(stdout, usage)
		return 0
	}
	// Claude would then keep its files elsewhere, and what is read here would not be what it purges.
	if os.Getenv("CLAUDE_CONFIG_DIR") != "" {
		return m.fail(1, "CLAUDE_CONFIG_DIR is set, and clean only knows ~/.claude. Nothing was changed")
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return m.fail(1, "%v", err)
	}
	c := &cleaner{manager: m, claude: claudeAt(home), state: filepath.Join(xdg("XDG_STATE_HOME", home, ".local", "state"), "skein", "clean")}
	switch {
	case len(args) == 0:
		return c.report()
	case args[0] == "--undo" && len(args) == 1:
		return c.list()
	case args[0] == "--undo" && len(args) == 2:
		return c.undo(args[1])
	case args[0] == "--forget" && len(args) == 2:
		return c.forget(args[1])
	case len(args) == 1 && args[0] != "" && !strings.HasPrefix(args[0], "-"):
		return c.one(args[0])
	}
	return m.fail(exitUsage, "usage: skein-core clean [<project> | --undo [<id>] | --forget <id>]")
}

func (c *cleaner) lookAtBrain() {
	if _, err := exec.LookPath("brain"); err != nil {
		c.noNotes = "the brain command is not installed"
		return
	}
	answer, err := askBrain("project", "--list", "--json")
	if err != nil || answer.Outcome == "unavailable" {
		c.noNotes = "there is no readable Brain"
		return
	}
	c.vault, c.projects = answer.Vault, answer.Projects
	ctx, cancel := context.WithTimeout(context.Background(), cleanTimeout)
	defer cancel()
	help := exec.CommandContext(ctx, "brain", "help")
	help.WaitDelay = time.Second
	if out, _ := help.CombinedOutput(); !strings.Contains(string(out), "lifecycle") {
		c.noNotes = "this brain is too old to change a project's records (it has no lifecycle command)"
	}
}

// linkedID is the project whose folder in the vault a memory link leads to.
func (c *cleaner) linkedID(target string) string {
	if c.vault == "" || target == "" {
		return ""
	}
	for _, vault := range []string{c.vault, resolve(c.vault)} {
		rest, ok := strings.CutPrefix(target, filepath.Clean(vault)+"/")
		if !ok {
			continue
		}
		parts := strings.Split(strings.TrimPrefix(rest, "archive/"), "/")
		if len(parts) > 1 && parts[0] == "projects" {
			// An archived project's old links lead to where its folder was.
			for _, p := range c.projects {
				if filepath.Base(p.Path) == parts[1] {
					return p.ID
				}
			}
		}
	}
	return ""
}

func gitIn(dir string, args ...string) string {
	ctx, cancel := context.WithTimeout(context.Background(), cleanTimeout)
	defer cancel()
	// Without these, git status may write the index.
	cmd := exec.CommandContext(ctx, "git", append([]string{"--no-optional-locks", "-c", "core.fsmonitor=false", "-C", dir}, args...)...)
	cmd.WaitDelay = time.Second
	cmd.Env = slices.DeleteFunc(os.Environ(), func(v string) bool {
		return strings.HasPrefix(v, "GIT_DIR=") || strings.HasPrefix(v, "GIT_WORK_TREE=")
	})
	out, err := cmd.Output()
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(out))
}

func repository(dir string) string {
	common := gitIn(dir, "rev-parse", "--git-common-dir")
	if common == "" {
		return ""
	}
	if !filepath.IsAbs(common) {
		common = filepath.Join(dir, common)
	}
	return resolve(common)
}

// entries joins the folders by the Brain's identity, and else by where Claude's memory link leads.
func (c *cleaner) entries() ([]*cleanEntry, error) {
	c.lookAtBrain()
	folders, err := c.claude.folders()
	if err != nil {
		return nil, err
	}
	ids := map[*claudeFolder]string{}
	ambiguous := map[*claudeFolder]bool{}
	for _, f := range folders {
		if f.exists && c.vault != "" {
			answer, err := askBrain("project", "--json", f.path)
			if err == nil && answer.Outcome == "found" && len(answer.Projects) == 1 {
				ids[f] = answer.Projects[0].ID
				continue
			}
			if err == nil && answer.Outcome == "ambiguous" {
				ambiguous[f] = true
				continue
			}
		}
		ids[f] = c.linkedID(f.link)
	}
	// Folders are sorted by path, so a parent has its id before its subfolders are looked at.
	for _, child := range folders {
		if ids[child] != "" || ambiguous[child] || child.path == "" {
			continue
		}
		var parent *claudeFolder
		for _, p := range folders {
			if ids[p] != "" && p.path != "" && p.path != c.claude.home && strings.HasPrefix(child.path, p.path+"/") &&
				(parent == nil || len(p.path) > len(parent.path)) {
				parent = p
			}
		}
		// A repository of its own inside a project's folder is not that project.
		if parent != nil && (!child.exists || repository(child.path) == repository(parent.path)) {
			ids[child] = ids[parent]
		}
	}

	var all []*cleanEntry
	byID := map[string]*cleanEntry{}
	of := func(id string) *cleanEntry {
		e := byID[id]
		if e == nil {
			e = &cleanEntry{id: id}
			byID[id] = e
			all = append(all, e)
		}
		return e
	}
	for _, p := range c.projects {
		of(p.ID).project = p
	}
	for _, f := range folders {
		if ids[f] == "" {
			all = append(all, &cleanEntry{folders: []*claudeFolder{f}, ambiguous: ambiguous[f]})
		} else {
			e := of(ids[f])
			e.folders = append(e.folders, f)
		}
	}
	return all, nil
}

func (e *cleanEntry) title() string {
	switch {
	case e.id != "":
		return e.id
	case e.folders[0].path != "":
		return e.folders[0].path
	}
	return e.folders[0].name + " (path unknown)"
}

func (c *cleaner) temporary(f *claudeFolder) bool {
	path, home, sep := f.path, c.claude.home, "/"
	if path == "" {
		path, home, sep = f.name, claudeName(home), "-"
	}
	if strings.HasPrefix(path, home+sep) {
		return false
	}
	for _, dir := range []string{"/tmp", "/private/tmp", "/var/tmp", "/var/folders", "/private/var/folders", filepath.Clean(os.TempDir())} {
		if f.path == "" {
			dir = claudeName(dir)
		}
		if path == dir || strings.HasPrefix(path, dir+sep) {
			return true
		}
	}
	return false
}

func day(t time.Time) string { return t.Format("2006-01-02") }

func size(n int64) string {
	switch {
	case n >= 1<<30:
		return fmt.Sprintf("%.1f GB", float64(n)/(1<<30))
	case n >= 1<<20:
		return fmt.Sprintf("%.1f MB", float64(n)/(1<<20))
	}
	return fmt.Sprintf("%d kB", (n+1023)/1024)
}

// show prints one entry: what was observed, what follows from it and what is recommended.
func (c *cleaner) show(e *cleanEntry) {
	c.say("%s", e.title())
	var sessions, existing, known, inClaude, inCodex, otherMemory int
	var total int64
	var latest, active time.Time
	for _, f := range e.folders {
		state := "exists"
		switch {
		case f.path == "":
			state = "path unknown"
		case !f.exists:
			state = "does not exist"
		}
		if f.path != "" {
			known++
		}
		if f.exists {
			existing++
		}
		where := f.path
		if where == "" {
			where = f.name
		}
		c.say("  observed:    folder %s (%s)", where, state)
		sessions, total = sessions+f.sessions, total+f.size
		if f.latest.After(latest) {
			latest = f.latest
		}
		if f.claude() {
			inClaude++
		}
		if f.inCodex {
			inCodex++
		}
		if id := c.linkedID(f.link); id != "" && e.id != "" && id != e.id {
			otherMemory++
			c.say("  observed:    its memory link leads to the project %s", id)
		}
	}
	active = latest
	if sessions > 0 {
		c.say("  observed:    Claude sessions: %d, %s, latest %s", sessions, size(total), day(latest))
	} else {
		c.say("  observed:    Claude sessions: none, %s", size(total))
	}
	for _, f := range e.folders {
		if !f.exists {
			continue
		}
		var seconds int64
		if _, err := fmt.Sscan(gitIn(f.path, "log", "-1", "--format=%ct"), &seconds); err != nil {
			continue
		}
		commit := time.Unix(seconds, 0)
		changes := 0
		if out := gitIn(f.path, "status", "--porcelain"); out != "" {
			changes = strings.Count(out, "\n") + 1
		}
		c.say("  observed:    last commit %s, %d uncommitted changes in %s", day(commit), changes, f.path)
		if commit.After(active) {
			active = commit
		}
	}
	if e.project.ID != "" {
		brief := e.project.BriefUpdated
		if brief == "" {
			brief = "no date"
		}
		c.say("  observed:    Brain status %s, brief updated: %s", e.project.Status, brief)
		if t, err := time.Parse("2006-01-02", e.project.BriefUpdated); err == nil && e.project.Status == "active" && t.After(active) {
			active = t
		}
	}
	var registered []string
	if inClaude > 0 {
		registered = append(registered, "Claude")
	}
	if inCodex > 0 {
		registered = append(registered, "Codex")
	}
	if len(registered) > 0 {
		c.say("  observed:    registered with %s", strings.Join(registered, ", "))
	}

	status, confidence, advice := "dormant-candidate", "medium", "keep it, or mark it dormant"
	switch {
	case e.ambiguous || otherMemory > 0:
		status, confidence, advice = "duplicate-identity", "medium", "look at both records before changing either"
	case len(e.folders) > 0 && known == 0:
		status, confidence, advice = "unknown", "low", "leave it until you know which folder it was"
	case len(e.folders) > 0 && existing == 0 && e.project.ID == "" && sessions == 0:
		status, confidence, advice = "orphaned-config", "medium", "its registration can go"
	case len(e.folders) > 0 && existing == 0:
		status, confidence, advice = "missing-path", "high", "check whether it moved; if it is gone, its history can go"
	case time.Since(active) < recent:
		status, confidence, advice = "active", "high", "keep"
	case len(e.folders) == 0:
		status, confidence, advice = "unknown", "low", "decide later"
	}
	// Only advise what can be done for this entry.
	if status == "dormant-candidate" || status == "unknown" && known == len(e.folders) {
		switch {
		case e.project.Status == "dormant" || e.project.Status == "archived":
			advice = "keep it as it is"
		case e.project.ID == "" && inClaude > 0:
			advice = "keep it, or delete its history"
		case e.project.ID == "":
			advice = "keep"
		}
	}
	c.say("  inferred:    %s, confidence %s", status, confidence)
	c.say("  recommended: %s", advice)
}

func (c *cleaner) report() int {
	all, err := c.entries()
	if err != nil {
		return c.fail(1, "%v", err)
	}
	if c.noNotes != "" {
		c.say("Brain: %s, so only Claude's history can be cleaned up.\n", c.noNotes)
	}
	temporary, total := 0, int64(0)
	for _, e := range all {
		for _, f := range e.folders {
			total += f.size
		}
		if e.id == "" && c.temporary(e.folders[0]) {
			temporary++
			continue
		}
		c.show(e)
		c.say("")
	}
	if temporary > 0 {
		c.say("System temporary folders: %d\n", temporary)
	}
	c.say("\"Little recent activity\" (dormant-candidate) means no session, commit or brief update for 90 days.")
	c.say("Claude deletes sessions itself after a while, so few sessions prove little.")
	c.say("Merged or renamed projects are not detected.")
	c.say("Not looked at: what transcripts say, agent configuration (see /doctor prompt-audit and /memory in Claude),")
	c.say("Codex's data beyond its registered projects, cloud sessions and other machines.")
	c.say("Total size of Claude's project folders: %s", size(total))
	return 0
}

func (c *cleaner) find(all []*cleanEntry, what string) *cleanEntry {
	for _, e := range all {
		if e.id == what {
			return e
		}
	}
	path, err := filepath.Abs(what)
	if err != nil {
		return nil
	}
	for _, e := range all {
		for _, f := range e.folders {
			if f.path != "" && (f.path == path || resolve(f.path) == resolve(path)) || f.name == what {
				return e
			}
		}
	}
	if c.vault != "" {
		if answer, err := askBrain("project", "--json", path); err == nil && answer.Outcome == "found" && len(answer.Projects) == 1 {
			return c.find(all, answer.Projects[0].ID)
		}
	}
	return nil
}

func (c *cleaner) read(question string) string {
	fmt.Fprintf(c.stdout, "%s ", question)
	answer, _ := c.readLine()
	return answer
}

type cleanLink struct{ Path, Target string }

// cleanRecord is kept with the backup and updated after each step, so that undo works after a stop at any point.
type cleanRecord struct {
	ID, Project string
	Created     time.Time
	Dirs        []string          // the folders saved under files/, by their original path
	Entries     map[string]string // key in ~/.claude.json to the file that holds its entry
	Links       []cleanLink
	Proposal    string
	BrainSaved  bool
	BrainUndone bool
	Done        []string
	Size        int64
}

func (c *cleaner) backup(id string) string { return filepath.Join(c.state, id) }

func (c *cleaner) keep(r *cleanRecord) error {
	data, err := json.MarshalIndent(r, "", "  ")
	if err != nil {
		return err
	}
	return replaceFile(filepath.Join(c.backup(r.ID), "record.json"), data)
}

var cleanID = regexp.MustCompile(`^\d{8}-\d{6}-[0-9a-f]{4}$`)

func (c *cleaner) load(id string) (*cleanRecord, error) {
	if !cleanID.MatchString(id) {
		return nil, fmt.Errorf("not a cleanup id: %q", id)
	}
	data, err := os.ReadFile(filepath.Join(c.backup(id), "record.json"))
	if err != nil {
		return nil, fmt.Errorf("there is no backup with the id %s", id)
	}
	r := &cleanRecord{}
	if err := json.Unmarshal(data, r); err != nil || r.ID != id {
		return nil, fmt.Errorf("the record of %s cannot be read", id)
	}
	return r, nil
}

// cleaning is what one run is about to do.
type cleaning struct {
	entry  *cleanEntry
	change string // of the Brain's records, "" to keep them
	// ownMemory makes "delete" mean Claude's own memory folders only: no Brain record and no link into a vault.
	ownMemory bool
	history   bool
	claude    string
	purges    []*claudeFolder
	plans     []purgePlan
	links     []cleanLink
	// memory are Claude's real memory folders, removed here when the history stays.
	memory []string
	notes  brainAnswer
}

// choose asks about the Brain and the history. ok is false when nothing is to be done.
func (c *cleaner) choose(w *cleaning) (ok bool, code int) {
	e := w.entry
	realMemory := slices.ContainsFunc(e.folders, func(f *claudeFolder) bool { return f.realMemory })
	var options []string
	question := "Memory and Brain records"
	if c.noNotes != "" {
		c.say("The Brain's records are not offered: %s.", c.noNotes)
	}
	switch {
	case c.noNotes == "" && e.project.ID != "":
		options = []string{"keep", "dormant", "archive", "delete"}
		switch e.project.Status {
		case "dormant":
			options = []string{"keep", "active", "archive", "delete"}
		case "archived":
			options = []string{"keep", "active", "dormant", "delete"}
		}
	case realMemory:
		w.ownMemory = true
		question = "Claude's own memory folder here, not any Brain records"
		options = []string{"keep", "delete"}
	}
	if options != nil {
		switch answer := c.read(fmt.Sprintf("%s: %s? [keep]", question, strings.Join(options, ", "))); {
		case answer == "" || answer == "keep":
		case slices.Contains(options, answer):
			w.change = answer
		default:
			return false, c.fail(1, "%q is not one of these. Nothing was changed", answer)
		}
	}
	if slices.ContainsFunc(e.folders, (*claudeFolder).claude) {
		switch answer := c.read("Claude's history: keep, delete? [keep]"); answer {
		case "", "keep":
		case "delete":
			w.history = true
		default:
			return false, c.fail(1, "%q is not one of these. Nothing was changed", answer)
		}
	}
	if w.change == "" && !w.history {
		c.say("Nothing was changed.")
		return false, 0
	}
	return true, 0
}

// nothingToPurge reads how claude purge says that it has nothing, which it does on standard error.
func nothingToPurge(errs string, code int) bool {
	return code == 1 && strings.Contains(errs, "No Claude Code project data found")
}

// dryRun is what claude purge would delete of a folder. found is false when it has nothing.
func (c *cleaner) dryRun(claude, folder string) (plan purgePlan, found bool, err error) {
	out, errs, code := call(claude, "purge", folder, "--dry-run")
	if nothingToPurge(errs, code) {
		return plan, false, nil
	}
	if code != 0 {
		return plan, false, fmt.Errorf("claude purge --dry-run failed for %s", folder)
	}
	plan, err = c.claude.parsePurge(out)
	return plan, err == nil, err
}

// recheck makes sure that the purges would still delete what the plan showed, and so what gets backed up.
func (c *cleaner) recheck(w *cleaning) error {
	for i, f := range w.purges {
		plan, _, err := c.dryRun(w.claude, f.path)
		if err != nil {
			return err
		}
		shown := w.plans[i]
		if !slices.Equal(plan.dirs, shown.dirs) || !slices.Equal(plan.entries, shown.entries) || plan.prompts != shown.prompts {
			return errors.New("something changed since the plan was shown; run it again")
		}
	}
	return nil
}

// check does every check, before anything is changed.
func (c *cleaner) check(w *cleaning) error {
	e := w.entry
	if w.history {
		path, found := findProgram("claude")
		if !found {
			return errors.New("claude is not installed")
		}
		w.claude = path
		if version := versionPattern.FindString(ask(path, "--version")); !sameSeries(version, purgeTested) {
			return fmt.Errorf("claude %s is not of the tested series %d.%d.%d, so its purge is not trusted",
				version, purgeTested[0], purgeTested[1], purgeTested[2])
		}
		for _, f := range e.folders {
			if !f.claude() {
				continue
			}
			if f.path == "" {
				c.say("The path of %s is unknown, so claude purge cannot be run for it. It stays.", f.name)
				continue
			}
			if f.shared {
				return fmt.Errorf("more than one path has Claude's name %s", f.name)
			}
			if f.realMemory && w.change != "delete" {
				return fmt.Errorf("claude purge would delete the memory in %s, which is a folder and not a link", c.claude.dirOf(f))
			}
			plan, found, err := c.dryRun(path, f.path)
			if err != nil {
				return err
			}
			if !found {
				continue
			}
			for _, dir := range plan.dirs {
				own := func(f *claudeFolder) bool { return c.claude.dirOf(f) == dir }
				if filepath.Dir(dir) == c.claude.projects && !slices.ContainsFunc(e.folders, own) {
					return fmt.Errorf("claude purge %s would also delete %s, which is not this project's", f.path, dir)
				}
			}
			w.purges, w.plans = append(w.purges, f), append(w.plans, plan)
		}
	}
	if w.change == "delete" {
		for _, f := range e.folders {
			if f.shared && f.realMemory {
				return fmt.Errorf("more than one path has Claude's name %s", f.name)
			}
			if f.realMemory && !slices.Contains(w.purges, f) {
				w.memory = append(w.memory, filepath.Join(c.claude.dirOf(f), "memory"))
			}
		}
		if e.id != "" && !w.ownMemory {
			// Every link to the project, also from a folder that is not its own.
			all, err := c.claude.folders()
			if err != nil {
				return err
			}
			for _, f := range all {
				if c.linkedID(f.link) == e.id {
					path := filepath.Join(c.claude.dirOf(f), "memory")
					target, err := os.Readlink(path)
					if err != nil {
						return err
					}
					w.links = append(w.links, cleanLink{path, target})
				}
			}
		}
	}
	if w.change != "" && !w.ownMemory && e.project.ID != "" {
		change := w.change
		answer, err := askBrain("lifecycle", e.id, change, "--json")
		if err != nil {
			return err
		}
		if answer.Outcome != "proposed" || answer.Proposal == "" {
			return fmt.Errorf("brain does not do this: %s", answer.why())
		}
		w.notes = answer
	}
	return nil
}

func (c *cleaner) showPlan(w *cleaning, backup string) {
	c.say("\nThe plan:")
	if w.notes.Proposal != "" {
		c.say("\nBrain: %s %s (vault %s)", w.change, w.entry.id, c.vault)
		for _, edit := range w.notes.Edits {
			c.say("  changes %s\n%s", edit.Path, strings.TrimRight(edit.Diff, "\n"))
		}
		for _, move := range w.notes.Moves {
			c.say("  moves %s to %s", move.From, move.To)
		}
		for _, path := range w.notes.Deletes {
			c.say("  deletes %s", path)
		}
		for _, m := range w.notes.Mentions {
			c.say("  stays, and mentions the project: %s:%d: %s", m.Path, m.Line, m.Text)
		}
		for _, warning := range w.notes.Warnings {
			c.say("  warning: %s", warning)
		}
	}
	for _, plan := range w.plans {
		c.say("\n%s", plan.text)
	}
	for _, path := range w.memory {
		c.say("\nRemoves Claude's memory folder %s", path)
	}
	for _, link := range w.links {
		c.say("Removes Claude's memory link %s", link.Path)
	}
	if len(w.plans) > 0 {
		c.say("\nWhat goes: transcripts, resume and rewind, file history, typed prompts and the entry in ~/.claude.json.")
		c.say("Up to 5 old copies of ~/.claude.json in ~/.claude/backups/ may still have that entry.")
	}
	c.say("What stays: your working folders and repositories, their instructions and settings, logins%s.",
		map[bool]string{true: "", false: " and Claude's history"}[w.history])
	c.say("Backup: %s", backup)
}

// save writes the backup. Nothing is changed before it is on disk, with its record.
func (c *cleaner) save(w *cleaning, r *cleanRecord) error {
	backup := c.backup(r.ID)
	if err := os.MkdirAll(c.state, 0o700); err != nil {
		return err
	}
	for _, outside := range []string{filepath.Join(c.claude.home, ".claude"), c.vault} {
		if outside != "" && within(resolve(c.state), outside) {
			return fmt.Errorf("the backups would be inside %s", outside)
		}
	}
	if err := os.Mkdir(backup, 0o700); err != nil {
		return err
	}
	history, err := readHistory(c.claude.history)
	if err != nil {
		return err
	}
	config, err := c.claude.configProjects()
	if err != nil {
		return err
	}
	dirs := slices.Clone(w.memory)
	paths, sessions := map[string]bool{}, map[string]bool{}
	for i, plan := range w.plans {
		dirs = append(dirs, plan.dirs...)
		for _, key := range append(plan.entries, w.purges[i].path) {
			paths[key] = true
		}
		files, _ := filepath.Glob(c.claude.dirOf(w.purges[i]) + "/*.jsonl")
		for _, file := range files {
			sessions[strings.TrimSuffix(filepath.Base(file), ".jsonl")] = true
		}
	}
	slices.Sort(dirs)
	r.Dirs = slices.Compact(dirs)
	for _, dir := range r.Dirs {
		rel, err := filepath.Rel(c.claude.home, dir)
		if err != nil {
			return err
		}
		target := filepath.Join(backup, "files", rel)
		if err := os.MkdirAll(filepath.Dir(target), 0o700); err != nil {
			return err
		}
		if err := copyTree(dir, target); err != nil {
			return err
		}
		_ = filepath.WalkDir(target, func(_ string, d fs.DirEntry, err error) error {
			if err == nil && d.Type().IsRegular() {
				if info, err := d.Info(); err == nil {
					r.Size += info.Size()
				}
			}
			return nil
		})
	}
	// More than the purge takes does no harm: undo adds only what is missing.
	var lines []byte
	kept := 0
	for _, line := range history {
		if paths[line.Project] || sessions[line.SessionID] {
			lines, kept = append(append(lines, line.raw...), '\n'), kept+1
		}
	}
	prompts := 0
	for _, plan := range w.plans {
		prompts += plan.prompts
	}
	if kept < prompts {
		return fmt.Errorf("claude purge would delete %d prompts, but only %d were found to back up", prompts, kept)
	}
	if err := replaceFile(filepath.Join(backup, "history.jsonl"), lines); err != nil {
		return err
	}
	r.Entries = map[string]string{}
	for key := range paths {
		if entry, ok := config[key]; ok {
			name := fmt.Sprintf("entry-%d.json", len(r.Entries))
			if err := replaceFile(filepath.Join(backup, name), entry); err != nil {
				return err
			}
			r.Entries[key] = name
		}
	}
	r.Links, r.Proposal = w.links, w.notes.Proposal
	syscall.Sync()
	return c.keep(r)
}

func (c *cleaner) stopped(r *cleanRecord, format string, a ...any) int {
	c.fail(1, format, a...)
	if len(r.Done) == 0 {
		c.say("Stopped. Nothing was recorded as done.")
	} else {
		c.say("Stopped. Done so far: %s.", strings.Join(r.Done, "; "))
	}
	c.say("To put back what is gone: skein-core clean --undo %s", r.ID)
	return 1
}

func (c *cleaner) done(r *cleanRecord, format string, a ...any) error {
	r.Done = append(r.Done, fmt.Sprintf(format, a...))
	return c.keep(r)
}

func (c *cleaner) apply(w *cleaning, r *cleanRecord) int {
	for _, f := range w.purges {
		if busy := c.claude.busy(w.entry.folders); busy != "" {
			return c.stopped(r, "a Claude session is now running in %s", busy)
		}
		if code := c.child(w.claude, "purge", f.path); code != 0 {
			return c.stopped(r, "claude purge did not delete %s", f.path)
		}
		if err := c.done(r, "Claude's history of %s deleted", f.path); err != nil {
			return c.stopped(r, "%v", err)
		}
	}
	if r.Proposal != "" {
		answer, err := askBrain("save", r.Proposal, "--json")
		if err != nil {
			return c.stopped(r, "%v", err)
		}
		if answer.Outcome != "saved" {
			return c.stopped(r, "brain did not save: %s", answer.why())
		}
		c.warnings(answer)
		r.BrainSaved = true
		if err := c.done(r, "Brain records: %s", w.change); err != nil {
			return c.stopped(r, "%v", err)
		}
	}
	if busy := c.claude.busy(w.entry.folders); busy != "" && len(w.memory) > 0 {
		return c.stopped(r, "a Claude session is now running in %s", busy)
	}
	for _, path := range w.memory {
		if err := os.RemoveAll(path); err != nil {
			return c.stopped(r, "%v", err)
		}
		if err := c.done(r, "removed %s", path); err != nil {
			return c.stopped(r, "%v", err)
		}
	}
	for _, link := range w.links {
		// The purge may have removed it already.
		if target, err := os.Readlink(link.Path); err != nil || target != link.Target {
			continue
		}
		if err := os.Remove(link.Path); err != nil {
			return c.stopped(r, "%v", err)
		}
		if err := c.done(r, "removed the memory link %s", link.Path); err != nil {
			return c.stopped(r, "%v", err)
		}
	}
	return 0
}

func (c *cleaner) warnings(answer brainAnswer) {
	for _, warning := range answer.Warnings {
		c.say("brain warns: %s", warning)
	}
}

// verify looks only at what was asked.
func (c *cleaner) verify(w *cleaning, existed []string) error {
	for _, f := range w.purges {
		_, errs, code := call(w.claude, "purge", f.path, "--dry-run")
		if !nothingToPurge(errs, code) {
			return fmt.Errorf("claude purge still finds data for %s", f.path)
		}
	}
	if w.notes.Proposal != "" {
		answer, err := askBrain("project", "--json", "--project", w.entry.id)
		if err != nil {
			return err
		}
		want := map[string]string{"archive": "archived"}[w.change]
		if want == "" {
			want = w.change
		}
		if w.change == "delete" && answer.Outcome != "none" ||
			w.change != "delete" && (len(answer.Projects) != 1 || answer.Projects[0].Status != want) {
			return fmt.Errorf("brain does not show the project as expected: %s", answer.why())
		}
	}
	for _, path := range existed {
		if _, err := os.Stat(path); err != nil {
			return fmt.Errorf("the working folder %s is gone", path)
		}
	}
	return nil
}

func (c *cleaner) one(what string) int {
	if !isTerminal() {
		return c.fail(1, "clean asks before it changes anything, so it needs a terminal. Nothing was changed")
	}
	all, err := c.entries()
	if err != nil {
		return c.fail(1, "%v", err)
	}
	e := c.find(all, what)
	if e == nil {
		return c.fail(1, "no project or folder like that: %s", what)
	}
	if busy := c.claude.busy(e.folders); busy != "" {
		return c.fail(1, "a Claude session is running in %s. Nothing was changed", busy)
	}
	c.show(e)
	w := &cleaning{entry: e}
	if ok, code := c.choose(w); !ok {
		return code
	}
	if err := c.check(w); err != nil {
		return c.fail(1, "%v. Nothing was changed", err)
	}
	if len(w.purges) == 0 && len(w.memory) == 0 && len(w.links) == 0 && w.notes.Proposal == "" {
		c.say("There is nothing to delete. Nothing was changed.")
		return 0
	}
	random := make([]byte, 2)
	if _, err := rand.Read(random); err != nil {
		return c.fail(1, "%v", err)
	}
	r := &cleanRecord{ID: fmt.Sprintf("%s-%x", time.Now().Format("20060102-150405"), random), Project: e.title(), Created: time.Now()}
	c.showPlan(w, c.backup(r.ID))
	if !c.confirm("Apply this plan?") {
		c.say("Nothing was changed.")
		return 0
	}
	if busy := c.claude.busy(e.folders); busy != "" {
		return c.fail(1, "a Claude session is running in %s. Nothing was changed", busy)
	}
	var existed []string
	for _, f := range e.folders {
		if f.exists {
			existed = append(existed, f.path)
		}
	}
	if err := c.recheck(w); err != nil {
		return c.fail(1, "%v. Nothing was changed", err)
	}
	if err := c.save(w, r); err != nil {
		// Without its record it is not a backup, and nothing was changed yet.
		os.RemoveAll(c.backup(r.ID))
		return c.fail(1, "the backup failed: %v. Nothing was changed", err)
	}
	if code := c.apply(w, r); code != 0 {
		return code
	}
	if err := c.verify(w, existed); err != nil {
		return c.stopped(r, "the check afterwards failed: %v", err)
	}
	c.say("\nDone: %s.", strings.Join(r.Done, "; "))
	c.say("Undo: skein-core clean --undo %s", r.ID)
	c.say("Backup: %s, %s", c.backup(r.ID), size(r.Size))
	if c.confirm("Delete the backup now? It cannot be undone afterwards. No keeps it.") {
		return c.drop(r)
	}
	return 0
}

func (c *cleaner) list() int {
	entries, _ := os.ReadDir(c.state)
	n := 0
	for _, entry := range entries {
		if r, err := c.load(entry.Name()); err == nil {
			done := strings.Join(r.Done, "; ")
			if done == "" {
				done = "nothing recorded as done"
			}
			c.say("%s  %s  %s  %s\n  %s", r.ID, day(r.Created), size(r.Size), r.Project, done)
			n++
		}
	}
	if n == 0 {
		c.say("There are no backups.")
	}
	return 0
}

func (c *cleaner) undo(id string) int {
	r, err := c.load(id)
	if err != nil {
		return c.fail(1, "%v", err)
	}
	if len(c.claude.running()) > 0 {
		return c.fail(1, "a Claude session is running, and Claude writes the same files. End it first. Nothing was changed")
	}
	backup := c.backup(id)
	var left []string
	failed := false
	problem := func(err error) {
		if err != nil {
			c.fail(1, "%v", err)
			failed = true
		}
	}
	for _, dir := range r.Dirs {
		rel, err := filepath.Rel(c.claude.home, dir)
		root := filepath.Dir(dir)
		if filepath.Base(dir) == "memory" {
			root = filepath.Dir(root)
		}
		if err != nil || root != c.claude.projects && root != c.claude.fileHistory {
			problem(fmt.Errorf("the record names a folder that is not Claude's: %s", dir))
			continue
		}
		if err := os.MkdirAll(filepath.Dir(dir), 0o700); err != nil {
			problem(err)
			continue
		}
		kept, err := restoreTree(filepath.Join(backup, "files", rel), dir)
		left = append(left, kept...)
		problem(err)
	}
	for _, link := range r.Links {
		if target, err := os.Readlink(link.Path); err == nil && target == link.Target {
			continue
		}
		if _, err := os.Lstat(link.Path); err == nil {
			left = append(left, link.Path)
			continue
		}
		problem(errors.Join(os.MkdirAll(filepath.Dir(link.Path), 0o700), os.Symlink(link.Target, link.Path)))
	}
	problem(restoreHistory(c.claude.history, filepath.Join(backup, "history.jsonl")))
	// Each is added at the start, so go backwards to leave them in order.
	for _, key := range slices.Backward(slices.Sorted(maps.Keys(r.Entries))) {
		saved := filepath.Join(backup, r.Entries[key])
		entry, err := os.ReadFile(saved)
		if err == nil {
			var differs bool
			if differs, err = c.claude.addEntry(key, entry); differs {
				left = append(left, fmt.Sprintf("the entry of %s in ~/.claude.json (the old one is in %s)", key, saved))
			}
		}
		problem(err)
	}
	if r.Proposal != "" && !r.BrainUndone {
		answer, err := askBrain("undo", r.Proposal, "--json")
		switch {
		case err == nil && answer.Outcome == "undone":
			c.warnings(answer)
			r.BrainUndone = true
			problem(c.keep(r))
		case err == nil && !r.BrainSaved:
			c.say("This cleanup recorded no change to the Brain, and brain had nothing to undo: %s", answer.why())
		case err != nil:
			problem(err)
		default:
			problem(fmt.Errorf("brain did not undo: %s", answer.why()))
		}
	}
	for _, path := range left {
		c.say("Left alone, something else is there now: %s", path)
	}
	if failed {
		return c.fail(1, "not everything was put back. Run it again after fixing this: skein-core clean --undo %s", id)
	}
	c.say("Put back. The backup stays until: skein-core clean --forget %s", id)
	return 0
}

// drop deletes a backup, and brain's part of it.
func (c *cleaner) drop(r *cleanRecord) int {
	if r.Proposal != "" {
		answer, err := askBrain("forget", r.Proposal, "--json")
		if r.BrainSaved && (err != nil || answer.Outcome == "unavailable") {
			return c.fail(1, "brain could not delete its backup, so this one stays too")
		}
		if r.BrainSaved && answer.Outcome != "forgotten" {
			c.say("brain: %s", answer.why())
		}
	}
	if err := os.RemoveAll(c.backup(r.ID)); err != nil {
		return c.fail(1, "%v", err)
	}
	c.say("The backup is deleted.")
	return 0
}

func (c *cleaner) forget(id string) int {
	r, err := c.load(id)
	if err != nil {
		return c.fail(1, "%v", err)
	}
	if !isTerminal() {
		return c.fail(1, "this asks first, so it needs a terminal. Nothing was deleted")
	}
	if !c.confirm(fmt.Sprintf("Delete the backup of %s (%s)? The cleanup cannot be undone afterwards.", r.Project, size(r.Size))) {
		c.say("Nothing was deleted.")
		return 0
	}
	return c.drop(r)
}
