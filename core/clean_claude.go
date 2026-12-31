// What `skein-core clean` knows about Claude Code's own files and about `claude purge`.
package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// purgeTested is the version whose `claude purge` was seen to print what parsePurge reads.
var purgeTested = [3]int{2, 1, 358}

// linkFile is a variable for the tests of the copy.
var linkFile = os.Link

var notInName = regexp.MustCompile(`[^a-zA-Z0-9]`)

// claudeName is what Claude calls a folder under projects/. It cannot be turned back into the path.
func claudeName(path string) string { return notInName.ReplaceAllString(path, "-") }

type claudeFiles struct {
	home, projects, fileHistory, history, config, sessions string
}

func claudeAt(home string) claudeFiles {
	dir := filepath.Join(home, ".claude")
	return claudeFiles{home, dir + "/projects", dir + "/file-history", dir + "/history.jsonl", home + "/.claude.json", dir + "/sessions"}
}

// claudeFolder is everything that is known about one folder that an agent was used in.
type claudeFolder struct {
	name, path                        string // path is "" when unknown
	exists, stored, inConfig, inCodex bool   // stored: it has a folder under projects/
	shared, inHistory                 bool   // shared: two paths have this name
	sessions                          int
	size                              int64
	latest                            time.Time
	link                              string // the memory link's target
	realMemory                        bool
}

// claude reports whether Claude has anything of this folder.
func (f *claudeFolder) claude() bool { return f.stored || f.inConfig || f.inHistory }

func (c claudeFiles) dirOf(f *claudeFolder) string { return filepath.Join(c.projects, f.name) }

func (c claudeFiles) configProjects() (map[string]json.RawMessage, error) {
	data, err := os.ReadFile(c.config)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	}
	var config struct {
		Projects map[string]json.RawMessage `json:"projects"`
	}
	// The error's text could quote the file, which holds account data.
	if err != nil || json.Unmarshal(data, &config) != nil {
		return nil, errors.New("~/.claude.json could not be read")
	}
	return config.Projects, nil
}

type historyLine struct {
	raw       []byte
	Project   string `json:"project"`
	SessionID string `json:"sessionId"`
	Timestamp int64  `json:"timestamp"`
}

func readHistory(path string) ([]historyLine, error) {
	data, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	} else if err != nil {
		return nil, err
	}
	var lines []historyLine
	for raw := range bytes.Lines(data) {
		line := historyLine{}
		_ = json.Unmarshal(raw, &line)
		line.raw = bytes.TrimSuffix(raw, []byte("\n"))
		lines = append(lines, line)
	}
	return lines, nil
}

func codexProjects(home string) []string {
	data, _ := os.ReadFile(filepath.Join(home, ".codex", "config.toml"))
	var paths []string
	for line := range strings.Lines(string(data)) {
		rest, ok := strings.CutPrefix(strings.TrimSpace(line), `[projects."`)
		if path, closed := strings.CutSuffix(rest, `"]`); ok && closed {
			paths = append(paths, path)
		}
	}
	return paths
}

// transcriptPath reads the first lines of one transcript for the folder it was made in.
func transcriptPath(dir, name string) string {
	files, _ := filepath.Glob(filepath.Join(dir, "*.jsonl"))
	if len(files) == 0 {
		return ""
	}
	file, err := os.Open(files[0])
	if err != nil {
		return ""
	}
	defer file.Close()
	lines := bufio.NewReader(io.LimitReader(file, 4<<20))
	for range 50 {
		line, err := lines.ReadBytes('\n')
		var entry struct {
			Cwd string `json:"cwd"`
		}
		if json.Unmarshal(line, &entry) == nil && claudeName(entry.Cwd) == name {
			return entry.Cwd
		}
		if err != nil {
			break
		}
	}
	return ""
}

// folders lists every folder that Claude or Codex left a trace of.
func (c claudeFiles) folders() ([]*claudeFolder, error) {
	config, err := c.configProjects()
	if err != nil {
		return nil, err
	}
	history, err := readHistory(c.history)
	if err != nil {
		return nil, err
	}
	byName := map[string]*claudeFolder{}
	at := func(name, path string) *claudeFolder {
		f := byName[name]
		if f == nil {
			f = &claudeFolder{name: name}
			byName[name] = f
		}
		if path != "" && f.path != "" && f.path != path {
			f.shared = true
		} else if path != "" {
			f.path = path
		}
		return f
	}
	for path := range config {
		at(claudeName(path), path).inConfig = true
	}
	for _, line := range history {
		if filepath.IsAbs(line.Project) {
			at(claudeName(line.Project), line.Project).inHistory = true
		}
	}
	for _, path := range codexProjects(c.home) {
		at(claudeName(path), path).inCodex = true
	}
	entries, err := os.ReadDir(c.projects)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return nil, err
	}
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		f := at(e.Name(), "")
		f.stored = true
		dir := c.dirOf(f)
		_ = filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
			if err != nil || d.IsDir() {
				return nil
			}
			info, err := d.Info()
			if err != nil {
				return nil
			}
			f.size += info.Size()
			if filepath.Dir(path) == dir && strings.HasSuffix(path, ".jsonl") {
				f.sessions++
				if info.ModTime().After(f.latest) {
					f.latest = info.ModTime()
				}
			}
			return nil
		})
		memory := filepath.Join(dir, "memory")
		if target, err := os.Readlink(memory); err == nil {
			if !filepath.IsAbs(target) {
				target = filepath.Join(dir, target)
			}
			f.link = filepath.Clean(target)
		} else {
			f.realMemory = hasFiles(memory)
		}
		if f.path == "" {
			f.path = transcriptPath(dir, f.name)
		}
	}
	var all []*claudeFolder
	for _, f := range byName {
		if f.path != "" {
			info, err := os.Stat(f.path)
			f.exists = err == nil && info.IsDir()
		}
		all = append(all, f)
	}
	slices.SortFunc(all, func(a, b *claudeFolder) int { return strings.Compare(a.path+"\x00"+a.name, b.path+"\x00"+b.name) })
	return all, nil
}

func hasFiles(dir string) bool {
	found := false
	_ = filepath.WalkDir(dir, func(_ string, d fs.DirEntry, err error) error {
		// What cannot be read counts as content.
		if err != nil && !errors.Is(err, fs.ErrNotExist) || err == nil && !d.IsDir() {
			found = true
		}
		return nil
	})
	return found
}

// running returns the folders of the Claude sessions whose process lives. "" is one whose folder is unknown.
func (c claudeFiles) running() []string {
	files, _ := filepath.Glob(c.sessions + "/*.json")
	var folders []string
	for _, file := range files {
		var session struct {
			Pid int    `json:"pid"`
			Cwd string `json:"cwd"`
		}
		data, err := os.ReadFile(file)
		if err != nil || json.Unmarshal(data, &session) != nil {
			session.Pid, _ = strconv.Atoi(strings.TrimSuffix(filepath.Base(file), ".json"))
		}
		if session.Pid <= 0 {
			continue
		}
		if err := syscall.Kill(session.Pid, 0); err == nil || errors.Is(err, syscall.EPERM) {
			folders = append(folders, session.Cwd)
		}
	}
	return folders
}

// busy is the first of the folders in which, or under which, a Claude session is running.
func (c claudeFiles) busy(folders []*claudeFolder) string {
	for _, cwd := range c.running() {
		for _, f := range folders {
			if f.path == "" {
				continue
			}
			if cwd == "" || cwd == f.path || resolve(cwd) == resolve(f.path) || within(resolve(cwd), f.path) {
				return f.path
			}
		}
	}
	return ""
}

type purgePlan struct {
	text    string
	dirs    []string
	entries []string // keys of projects in ~/.claude.json
	prompts int
}

var (
	purgeItem  = regexp.MustCompile(`^  ([a-z]+):\s+(\S.*)$`)
	purgeCount = regexp.MustCompile(`^Dry run: (\d+) item\(s\) would be deleted\.$`)
	purgeEntry = regexp.MustCompile(`^projects\["(.*)"\]$`)
)

// parsePurge reads `claude purge --dry-run`. Whatever it does not know stops the cleanup.
func (c claudeFiles) parsePurge(out string) (purgePlan, error) {
	plan := purgePlan{text: strings.Trim(out, "\n")}
	lines := strings.Split(plan.text, "\n")
	if len(lines) < 3 || !strings.HasPrefix(lines[0], "Purge plan for ") || lines[1] != "" {
		return plan, errors.New("the dry run does not start as expected")
	}
	last := purgeCount.FindStringSubmatch(lines[len(lines)-1])
	if last == nil {
		return plan, errors.New("the dry run does not end with the number of items")
	}
	read := 0
	for i := 2; i < len(lines)-1 && lines[i] != ""; i += 2 {
		item := purgeItem.FindStringSubmatch(lines[i])
		if item == nil || !strings.HasPrefix(lines[i+1], "   ") {
			return plan, fmt.Errorf("the dry run has a line of an unknown kind: %q", lines[i])
		}
		value := item[2]
		switch item[1] {
		case "dir":
			dir, err := c.ownDir(value)
			if err != nil {
				return plan, err
			}
			plan.dirs = append(plan.dirs, dir)
		case "config":
			key := purgeEntry.FindStringSubmatch(value)
			if key == nil {
				return plan, fmt.Errorf("the dry run names an unknown setting: %q", value)
			}
			plan.entries = append(plan.entries, key[1])
		case "filter":
			count, _, _ := strings.Cut(strings.TrimSpace(lines[i+1]), " ")
			n, err := strconv.Atoi(count)
			if err != nil || resolve(c.expand(value)) != resolve(c.history) {
				return plan, fmt.Errorf("the dry run filters something unknown: %q", value)
			}
			plan.prompts = n
		default:
			return plan, fmt.Errorf("the dry run has an item of an unknown kind: %q", item[1])
		}
		read++
	}
	if n, _ := strconv.Atoi(last[1]); n != read {
		return plan, fmt.Errorf("the dry run counts %s items, but %d were read", last[1], read)
	}
	return plan, nil
}

func (c claudeFiles) expand(path string) string {
	if rest, ok := strings.CutPrefix(path, "~/"); ok {
		return filepath.Join(c.home, rest)
	}
	return path
}

// ownDir accepts only a real folder directly in Claude's projects or file-history.
func (c claudeFiles) ownDir(value string) (string, error) {
	path := c.expand(value)
	info, err := os.Lstat(path)
	if filepath.IsAbs(path) && path == filepath.Clean(path) && err == nil && info.IsDir() {
		for _, root := range []string{c.projects, c.fileHistory} {
			if resolve(filepath.Dir(path)) == resolve(root) {
				return filepath.Join(root, filepath.Base(path)), nil
			}
		}
	}
	return "", fmt.Errorf("the dry run names a folder that is not one of Claude's own: %q", value)
}

// copyTree hard links where it can, so that it takes no time and no space.
func copyTree(from, to string) error {
	return filepath.WalkDir(from, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		target := to + strings.TrimPrefix(path, from)
		switch {
		case d.IsDir():
			return os.MkdirAll(target, 0o700)
		case d.Type()&fs.ModeSymlink != 0:
			link, err := os.Readlink(path)
			if err != nil {
				return err
			}
			return os.Symlink(link, target)
		case !d.Type().IsRegular():
			return nil
		}
		return copyFile(path, target)
	})
}

// copyFile never writes over anything.
func copyFile(from, to string) error {
	if linkFile(from, to) == nil {
		return nil
	}
	source, err := os.Open(from)
	if err != nil {
		return err
	}
	defer source.Close()
	target, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	_, err = io.Copy(target, source)
	if err = errors.Join(err, target.Close()); err != nil {
		os.Remove(to)
	}
	return err
}

// restoreTree puts back what is missing, and returns what it left alone because something else is there now.
func restoreTree(from, to string) (left []string, err error) {
	err = filepath.WalkDir(from, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		target := to + strings.TrimPrefix(path, from)
		info, statErr := os.Lstat(target)
		missing := errors.Is(statErr, fs.ErrNotExist)
		if statErr != nil && !missing {
			return statErr
		}
		switch {
		case d.IsDir():
			if missing {
				return os.MkdirAll(target, 0o700)
			}
			// Never write through a link: it may lead into the vault.
			if !info.IsDir() {
				left = append(left, target)
				return fs.SkipDir
			}
		case d.Type()&fs.ModeSymlink != 0:
			link, err := os.Readlink(path)
			if err != nil {
				return err
			}
			if missing {
				return os.Symlink(link, target)
			}
			if now, _ := os.Readlink(target); now != link {
				left = append(left, target)
			}
		case missing:
			return copyFile(path, target)
		case !sameContent(path, target):
			left = append(left, target)
		}
		return nil
	})
	return left, err
}

func sameContent(a, b string) bool {
	x, errX := os.Lstat(a)
	y, errY := os.Lstat(b)
	if errX != nil || errY != nil || !y.Mode().IsRegular() {
		return false
	}
	if os.SameFile(x, y) {
		return true
	}
	if x.Size() != y.Size() {
		return false
	}
	one, errX := os.ReadFile(a)
	two, errY := os.ReadFile(b)
	return errX == nil && errY == nil && bytes.Equal(one, two)
}

// replaceFile writes a new file next to the old one and renames it, so that there is always a whole one.
func replaceFile(path string, data []byte) error {
	path = resolve(path)
	mode := fs.FileMode(0o600)
	if info, err := os.Stat(path); err == nil {
		mode = info.Mode().Perm()
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), ".skein-*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	_, err = tmp.Write(data)
	if err := errors.Join(err, tmp.Chmod(mode), tmp.Sync(), tmp.Close()); err != nil {
		return err
	}
	if err := os.Rename(tmp.Name(), path); err != nil {
		return err
	}
	dir, err := os.Open(filepath.Dir(path))
	if err != nil {
		return err
	}
	return errors.Join(dir.Sync(), dir.Close())
}

// restoreHistory merges the saved prompts into the history by their time.
func restoreHistory(path, saved string) error {
	old, err := readHistory(saved)
	if err != nil || len(old) == 0 {
		return err
	}
	now, err := readHistory(path)
	if err != nil {
		return err
	}
	there := map[string]int{}
	for _, line := range now {
		there[string(line.raw)]++
	}
	var missing []historyLine
	for _, line := range old {
		if there[string(line.raw)] > 0 {
			there[string(line.raw)]--
		} else {
			missing = append(missing, line)
		}
	}
	if len(missing) == 0 {
		return nil
	}
	slices.SortStableFunc(missing, func(a, b historyLine) int { return int(min(max(a.Timestamp-b.Timestamp, -1), 1)) })
	var out bytes.Buffer
	write := func(line historyLine) { out.Write(line.raw); out.WriteByte('\n') }
	for _, line := range now {
		for len(missing) > 0 && missing[0].Timestamp < line.Timestamp {
			write(missing[0])
			missing = missing[1:]
		}
		write(line)
	}
	for _, line := range missing {
		write(line)
	}
	return replaceFile(path, out.Bytes())
}

// addEntry puts one project's entry into ~/.claude.json and leaves every other byte as it was.
// An entry that is there stays, and differs reports that it is not the given one.
func (c claudeFiles) addEntry(key string, entry []byte) (differs bool, err error) {
	projects, err := c.configProjects()
	if err != nil {
		return false, err
	}
	if now, there := projects[key]; there {
		var a, b bytes.Buffer
		err := errors.Join(json.Compact(&a, now), json.Compact(&b, entry))
		return err != nil || !bytes.Equal(a.Bytes(), b.Bytes()), nil
	}
	data, err := os.ReadFile(c.config)
	if err != nil {
		return false, errors.New("~/.claude.json could not be read")
	}
	var name bytes.Buffer
	encoder := json.NewEncoder(&name)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(key); err != nil {
		return false, err
	}
	member := strings.TrimSuffix(name.String(), "\n") + ": " + string(entry)

	at, depth := int64(-1), 0
	decoder := json.NewDecoder(bytes.NewReader(data))
	for top := true; ; {
		token, err := decoder.Token()
		if err != nil {
			break
		}
		if d, ok := token.(json.Delim); ok {
			if d == '{' || d == '[' {
				depth++
			} else {
				depth--
			}
			top = depth == 1
			continue
		}
		if depth != 1 {
			continue
		}
		if top && token == "projects" {
			if t, err := decoder.Token(); err == nil && t == json.Delim('{') {
				at = decoder.InputOffset()
			}
			break
		}
		top = !top // a key's value, or the next key
	}
	indent, end := "\n    ", "\n  "
	if at < 0 {
		at = int64(bytes.IndexByte(data, '{')) + 1
		member, indent, end = `"projects": {`+member+`}`, "\n  ", "\n"
	}
	rest := data[at:]
	if after := bytes.TrimLeft(rest, " \t\r\n"); len(after) > 0 && after[0] == '}' {
		member += end
		rest = after
	} else {
		member += ","
	}
	out := slices.Concat(data[:at], []byte(indent+member), rest)
	if at == 0 || !json.Valid(out) {
		return false, errors.New("~/.claude.json could not be changed")
	}
	return false, replaceFile(c.config, out)
}
