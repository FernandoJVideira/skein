package main

import (
	"errors"
	"os"
	"strings"
	"testing"
)

func TestClaudeName(t *testing.T) {
	if got := claudeName("/home/me/a.b_c-d"); got != "-home-me-a-b-c-d" {
		t.Error(got)
	}
}

func TestParsePurge(t *testing.T) {
	c := claudeAt(resolve(t.TempDir()))
	os.MkdirAll(c.projects+"/-x", 0o700)
	os.MkdirAll(c.projects+"/-x/deep", 0o700)
	os.Symlink(c.projects+"/-x", c.projects+"/-link")
	plan := func(items, count string) (purgePlan, error) {
		return c.parsePurge("\nPurge plan for /x:\n\n" + items +
			"\n\nPurging deletes data only on this computer, not anything stored by Anthropic.\n" +
			"Transcripts may stay for any git worktrees outside the project folder, even removed ones. Run `claude purge <path>` for each.\n" +
			"Dry run: " + count + " item(s) would be deleted.\n")
	}
	item := func(value string) string { return "  dir:    " + value + "\n           what\n" }
	got, err := plan(item("~/.claude/projects/-x")+"  filter: ~/.claude/history.jsonl\n           3 prompt(s) typed in this project\n", "2")
	if err != nil || len(got.dirs) != 1 || got.prompts != 3 {
		t.Errorf("%+v %v", got, err)
	}
	for _, bad := range []string{"~/.claude", "~/.claude/projects", "~/.claude/projects/-x/deep", "~/.claude/projects/-link",
		"~/.claude/projects/-x/..", c.home} {
		if _, err := plan(item(bad), "1"); err == nil {
			t.Errorf("%s is accepted", bad)
		}
	}
	if _, err := plan("  dir:  ~/.claude/projects/-x\n  dir:  y\n", "2"); err == nil {
		t.Error("an item without a description")
	}
}

func TestBackupCopies(t *testing.T) {
	old := linkFile
	t.Cleanup(func() { linkFile = old })
	for name, link := range map[string]func(string, string) error{
		"hard link": old,
		"copy":      func(string, string) error { return errors.New("another disk") },
	} {
		t.Run(name, func(t *testing.T) {
			linkFile = link
			dir := t.TempDir()
			os.MkdirAll(dir+"/from/sub", 0o700)
			os.WriteFile(dir+"/from/sub/a", []byte("text"), 0o600)
			os.Symlink("/nowhere", dir+"/from/memory")
			if err := copyTree(dir+"/from", dir+"/to"); err != nil {
				t.Fatal(err)
			}
			one, _ := os.Stat(dir + "/from/sub/a")
			two, err := os.Stat(dir + "/to/sub/a")
			if err != nil || os.SameFile(one, two) != (name == "hard link") || !sameContent(dir+"/from/sub/a", dir+"/to/sub/a") {
				t.Error(err)
			}
			if target, _ := os.Readlink(dir + "/to/memory"); target != "/nowhere" {
				t.Error(target)
			}
			// What a link now stands in for is not written through.
			os.RemoveAll(dir + "/from/sub")
			os.Symlink(t.TempDir(), dir+"/from/sub")
			left, err := restoreTree(dir+"/to", dir+"/from")
			if err != nil || len(left) != 1 || !strings.HasSuffix(left[0], "/sub") {
				t.Error(left, err)
			}
		})
	}
}

func TestRestoreHistoryAndEntry(t *testing.T) {
	c := claudeAt(t.TempDir())
	os.MkdirAll(c.home+"/.claude", 0o700)
	saved := c.home + "/saved"
	os.WriteFile(saved, []byte(`{"timestamp":1}`+"\n"+`{"timestamp":3}`+"\n"), 0o600)
	os.WriteFile(c.history, []byte(`{"timestamp":2,"big":12345678901234567890}`+"\n"), 0o640)
	for range 2 {
		if err := restoreHistory(c.history, saved); err != nil {
			t.Fatal(err)
		}
	}
	got, _ := os.ReadFile(c.history)
	if string(got) != `{"timestamp":1}`+"\n"+`{"timestamp":2,"big":12345678901234567890}`+"\n"+`{"timestamp":3}`+"\n" {
		t.Errorf("%s", got)
	}
	if info, _ := os.Stat(c.history); info.Mode().Perm() != 0o640 {
		t.Error(info.Mode())
	}
	for before, after := range map[string]string{
		`{"a":{"projects":1},"b":"projects","projects":{}}`: `{"a":{"projects":1},"b":"projects","projects":{` + "\n    " + `"/p&q": {"n":1}` + "\n  }}",
		`{"big":12345678901234567890}`:                      `{` + "\n  " + `"projects": {"/p&q": {"n":1}},"big":12345678901234567890}`,
	} {
		os.WriteFile(c.config, []byte(before), 0o600)
		if _, err := c.addEntry("/p&q", []byte(`{"n":1}`)); err != nil {
			t.Fatal(err)
		}
		if got, _ := os.ReadFile(c.config); string(got) != after {
			t.Errorf("%s\nwant %s", got, after)
		}
	}
}
