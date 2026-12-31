package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"skein-core/contract"
)

// box is a machine with a home, a Nix store and a Homebrew of its own. Only its stand-ins are in PATH.
type box struct {
	t                *testing.T
	root, home, bin  string
	shims, homeBin   string
	log, defaultPath string
}

func newBox(t *testing.T) box {
	t.Helper()
	root := resolve(t.TempDir())
	b := box{t: t, root: root, home: root + "/home", bin: root + "/bin", shims: root + "/shims",
		homeBin: root + "/home/.local/bin", log: root + "/log"}
	b.defaultPath = b.home + "/.config/skein/defaults/agent"
	for _, dir := range []string{b.home, b.bin, b.shims, b.homeBin} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("HOME", b.home)
	t.Setenv("PATH", strings.Join([]string{b.shims, b.bin, b.homeBin}, string(os.PathListSeparator)))
	t.Setenv("MISE_DATA_DIR", "")
	t.Setenv("XDG_DATA_HOME", "")
	t.Setenv("BOX", root)
	oldStore, oldSelection, oldInput := nixStore, nixSelection, input
	nixStore, nixSelection = root+"/store", root+"/selection"
	t.Cleanup(func() { nixStore, nixSelection, input = oldStore, oldSelection, oldInput })
	return b
}

// program writes a stand-in that logs how it was run and then does what the script says.
func (b box) program(path, script string) string {
	b.t.Helper()
	if !filepath.IsAbs(path) {
		path = b.bin + "/" + path
	}
	os.MkdirAll(filepath.Dir(path), 0o755)
	text := "#!/bin/sh\necho \"${0##*/} $*\" >>\"$BOX/log\"\n" + withTools(b.t, script) + "\n"
	if err := os.WriteFile(path, []byte(text), 0o755); err != nil {
		b.t.Fatal(err)
	}
	return path
}

func (b box) link(target, path string) {
	b.t.Helper()
	os.MkdirAll(filepath.Dir(path), 0o755)
	if err := os.Symlink(target, path); err != nil {
		b.t.Fatal(err)
	}
}

// mise makes the stand-in for mise. A shim is active when $BOX/active-<id> exists, and then holds the tool's name.
func (b box) mise(more string) {
	b.program("mise", `case "$1 $2" in
"which --plugin") @cat@ "$BOX/active-$3" ;;
which\ *) [ -f "$BOX/active-$2" ] ;;
esac || exit 1
if [ "$1" = which ]; then exit 0; fi
`+more)
}

func (b box) shim(id string) { b.link(b.bin+"/mise", b.shims+"/"+id) }

func (b box) write(path, text string) {
	b.t.Helper()
	os.MkdirAll(filepath.Dir(path), 0o755)
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		b.t.Fatal(err)
	}
}

func (b box) read(path string) string {
	data, _ := os.ReadFile(path)
	return string(data)
}

func (b box) core(answer string, args ...string) (code int, out, errs string) {
	input = strings.NewReader(answer)
	var o, e bytes.Buffer
	code = run(args, &o, &e)
	return code, o.String(), e.String()
}

// changes is what the stand-ins were run for, without the questions to mise.
func (b box) changes() string {
	var lines []string
	for line := range strings.Lines(b.read(b.log)) {
		if !strings.HasPrefix(line, "mise which") {
			lines = append(lines, line)
		}
	}
	return strings.Join(lines, "")
}

func TestOwner(t *testing.T) {
	tests := []struct {
		name, want string
		make       func(b box) string
	}{
		{"nix profile", "nix", func(b box) string {
			b.link(b.program(b.root+"/store/abc-claude/bin/claude", ""), b.bin+"/claude")
			return b.bin + "/claude"
		}},
		{"mise shim", "mise", func(b box) string { b.mise(""); b.shim("claude"); return b.shims + "/claude" }},
		{"mise installs", "mise", func(b box) string { return b.program(b.home+"/.local/share/mise/installs/claude/1/claude", "") }},
		{"MISE_DATA_DIR", "mise", func(b box) string {
			b.t.Setenv("MISE_DATA_DIR", b.root+"/data")
			return b.program(b.root+"/data/installs/claude/1/claude", "")
		}},
		{"XDG_DATA_HOME", "mise", func(b box) string {
			b.t.Setenv("XDG_DATA_HOME", b.root+"/xdg")
			return b.program(b.root+"/xdg/mise/installs/claude/1/claude", "")
		}},
		{"formula", "homebrew", func(b box) string {
			b.link(b.program(b.root+"/brew/Cellar/claude/1/bin/claude", ""), b.bin+"/claude")
			return b.bin + "/claude"
		}},
		{"cask", "homebrew", func(b box) string { return b.program(b.root+"/brew/Caskroom/claude-code/1/claude", "") }},
		{"home", "self", func(b box) string { return b.program(b.homeBin+"/claude", "") }},
		{"stub in the home", "script", func(b box) string { return b.program(b.homeBin+"/claude", "exit\nmise use -g claude") }},
		{"elsewhere", "unknown", func(b box) string { return b.program("claude", "") }},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b := newBox(t)
			if got := owner("claude", test.make(b)); got != test.want {
				t.Errorf("%s, want %s", got, test.want)
			}
		})
	}
}

func TestInactiveShim(t *testing.T) {
	b := newBox(t)
	b.mise("")
	b.shim("claude")
	if path, found := findProgram("claude"); found {
		t.Errorf("an inactive shim alone is found: %s", path)
	}
	if agent := answers(t, "--all")["claude"]; agent.Installed != contract.No || agent.ManagedBy != "" {
		t.Errorf("%+v", agent)
	}
	if code, _, errs := b.core("", "start", "claude"); code != 1 || !strings.Contains(errs, "not installed") {
		t.Errorf("code %d: %s", code, errs)
	}

	real := b.program(b.homeBin+"/claude", "")
	if path, _ := findProgram("claude"); path != real {
		t.Errorf("found %s, want %s", path, real)
	}
	if argv, code, errs := start(t, "claude"); code != 0 || len(argv) != 1 {
		t.Errorf("code %d, started %q: %s", code, argv, errs)
	}
	if agent := answers(t)["claude"]; agent.ManagedBy != "self" {
		t.Errorf("%+v", agent)
	}

	b.write(b.root+"/active-claude", "claude-code")
	if path, _ := findProgram("claude"); path != b.shims+"/claude" {
		t.Errorf("an active shim is passed over for %s", path)
	}
}

// codex from `npm install -g` in a Node that mise has: removing it through mise would remove Node.
func TestAgentInARuntime(t *testing.T) {
	npm := func(b box) string {
		node := b.home + "/.local/share/mise/installs/node/24"
		program := b.program(node+"/lib/node_modules/@openai/codex/bin/codex.js", "")
		b.link(program, node+"/bin/codex")
		return node + "/bin/codex"
	}
	for name, setup := range map[string]func(b box){
		"shim": func(b box) {
			b.program("mise", `case "$*" in
"which --plugin codex") echo node ;;
"which codex") echo "$HOME/.local/share/mise/installs/node/24/bin/codex" ;;
*) exit 1 ;;
esac`)
			npm(b)
			b.shim("codex")
		},
		"direct path": func(b box) {
			b.mise("")
			b.link(npm(b), b.bin+"/codex")
		},
	} {
		t.Run(name, func(t *testing.T) {
			b := newBox(t)
			setup(b)
			if agent := answers(t)["codex"]; agent.ManagedBy != "self" {
				t.Errorf("%+v", agent)
			}
			if code, _, errs := b.core("y\n", "remove", "codex"); code == 0 || !strings.Contains(errs, "managed by self") {
				t.Errorf("remove: code %d, %s", code, errs)
			}
			b.core("", "update", "codex")
			if ran := b.read(b.log); strings.Contains(ran, "unuse") || strings.Contains(ran, "upgrade") {
				t.Errorf("ran %s", ran)
			}
		})
	}
}

func TestDefault(t *testing.T) {
	b := newBox(t)
	b.program("codex", "")
	b.program("claude", "exit\nmise use -g claude")
	check := func(code int, out, says string, args ...string) {
		t.Helper()
		gotCode, gotOut, errs := b.core("", args...)
		if gotCode != code || gotOut != out || !strings.Contains(errs, says) || (says == "") != (errs == "") {
			t.Errorf("%v: code %d, printed %q, said %q", args, gotCode, gotOut, errs)
		}
	}
	check(0, "", "", "default")
	check(0, "", "", "default", "codex")
	check(0, "codex\n", "", "default")
	check(0, "", "", "default", "claude") // a stub counts
	check(1, "", "skein-core install pi", "default", "pi")
	check(exitUsage, "", "no such agent", "default", "vim")
	if got := b.read(b.defaultPath); got != "claude\n" {
		t.Errorf("file: %q", got)
	}
	check(0, "", "", "default", "none")
	check(0, "", "", "default", "none")
	check(0, "", "", "default")

	b.write(b.defaultPath, "vim\n")
	check(1, "", "unknown agent", "default")
	check(1, "", "unknown agent", "start")
	if got := b.changes(); got != "" {
		t.Errorf("choosing ran something: %s", got)
	}
}

func TestStartDefault(t *testing.T) {
	b := newBox(t)
	b.program("codex", "")
	if argv, code, errs := start(t); argv != nil || code != 1 || !strings.Contains(errs, "skein-core default <agent>") {
		t.Errorf("code %d, started %q, said %q", code, argv, errs)
	}
	b.write(b.defaultPath, "codex\n")
	for _, args := range [][]string{{}, {"--project", "shop"}} {
		if argv, code, errs := start(t, args...); code != 0 || len(argv) != 1 || argv[0] != "codex" {
			t.Errorf("%v: code %d, started %q, said %q", args, code, argv, errs)
		}
	}
	if code, _, errs := b.core("", "run"); code != exitUsage || !strings.Contains(errs, "needs an agent") {
		t.Errorf("code %d: %s", code, errs)
	}
}

func TestInstall(t *testing.T) {
	// what a successful installation leaves behind
	const adds = `[ "$1" = use ] || [ "$2" = install ] || [ "$1" = install ] || exit 0
printf '#!/bin/sh\n' >"$BOX/bin/omp"; @chmod@ +x "$BOX/bin/omp"`
	tests := []struct {
		name  string
		setup func(b box)
		code  int
		ran   string
		says  string
	}{
		{"already there", func(b box) { b.program("omp", "") }, 0, "", "managed by unknown"},
		{"a stub is there", func(b box) { b.program("omp", "exit\npnpm dlx omp") }, 0, "", "managed by script"},
		{"with mise", func(b box) { b.mise(adds) }, 0, "mise use -g github:can1357/oh-my-pi\n", "skein-core default omp"},
		{"mise fails", func(b box) { b.mise("exit 1") }, 1, "mise use -g github:can1357/oh-my-pi\n", "exit status 1"},
		{"nothing appears", func(b box) { b.mise("") }, 1, "mise use -g github:can1357/oh-my-pi\n", "still not in PATH"},
		{"no mise", func(box) {}, 1, "", "mise is not installed"},
		{"Nix", func(b box) { b.write(nixSelection, ""); b.mise(""); b.program("skein-ai", adds) }, 0, "skein-ai install omp\n", "skein-core default omp"},
		{"Nix, through skein-exec", func(b box) { b.write(nixSelection, ""); b.program("skein-exec", adds) }, 0, "skein-exec skein-ai install omp\n", "skein-core default omp"},
		{"Nix, a no", func(b box) { b.write(nixSelection, ""); b.program("skein-ai", "exit 1") }, 1, "skein-ai install omp\n", "exit status 1"},
		{"Nix, neither", func(b box) { b.write(nixSelection, ""); b.mise(adds) }, 1, "", "neither skein-ai nor skein-exec"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b := newBox(t)
			test.setup(b)
			code, out, errs := b.core("", "install", "omp")
			if code != test.code || b.changes() != test.ran || !strings.Contains(out+errs, test.says) {
				t.Errorf("code %d, ran %q, said %q", code, b.changes(), out+errs)
			}
			if b.read(b.defaultPath) != "" {
				t.Error("chose the agent")
			}
		})
	}
}

func TestUpdate(t *testing.T) {
	brew := func(b box) {
		b.link(b.program(b.root+"/brew/Caskroom/the-cask/1/claude", ""), b.bin+"/claude")
		b.program("brew", "")
	}
	tests := []struct {
		name, id string
		setup    func(b box)
		code     int
		ran      string
		says     string
	}{
		{"not installed", "claude", func(box) {}, 1, "", "not installed"},
		{"nix", "claude", func(b box) {
			b.write(nixSelection, "")
			b.link(b.program(b.root+"/store/x/claude", ""), b.bin+"/claude")
			b.program("skein-ai", "")
		}, 0, "skein-ai update\n", "update together"},
		{"mise, another tool name", "claude", func(b box) { b.mise(""); b.shim("claude"); b.write(b.root+"/active-claude", "claude-code\n") }, 0, "mise upgrade claude-code\n", ""},
		{"mise, no answer", "agy", func(b box) {
			b.mise("")
			b.program(b.home+"/.local/share/mise/installs/x/1/agy", "")
			b.link(b.home+"/.local/share/mise/installs/x/1/agy", b.bin+"/agy")
		}, 0, "mise upgrade antigravity-cli\n", ""},
		{"nix outside Skein", "claude", func(b box) {
			b.link(b.program(b.root+"/store/x/claude", ""), b.bin+"/claude")
			b.program("skein-ai", "")
		}, 1, "", "outside Skein"},
		{"claude, a versioned file", "claude", func(b box) {
			b.link(b.program(b.home+"/.local/share/claude/versions/1.2.3", ""), b.homeBin+"/claude")
		}, 0, "claude update\n", ""},
		{"mise names a runtime", "claude", func(b box) {
			b.mise("")
			b.program(b.home+"/.local/share/mise/installs/claude/1/claude", "")
			b.link(b.home+"/.local/share/mise/installs/claude/1/claude", b.bin+"/claude")
			b.write(b.root+"/active-claude", "node\n")
		}, 1, "", "is a runtime"},
		{"homebrew", "claude", brew, 0, "brew upgrade the-cask\n", ""},
		{"claude itself", "claude", func(b box) { b.program(b.homeBin+"/claude", "") }, 0, "claude update\n", ""},
		{"codex itself", "codex", func(b box) { b.program(b.homeBin+"/codex", "") }, 0, "codex update\n", ""},
		{"another's own", "pi", func(b box) { b.program(b.homeBin+"/pi", "") }, 1, "", "own installer"},
		{"script", "pi", func(b box) { b.program(b.homeBin+"/pi", "exit\npnpm dlx pi") }, 0, "", "each start"},
		{"system", "pi", func(b box) { b.program("pi", "") }, 1, "", "package manager"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b := newBox(t)
			test.setup(b)
			code, out, errs := b.core("", "update", test.id)
			if code != test.code || b.changes() != test.ran || !strings.Contains(out+errs, test.says) {
				t.Errorf("code %d, ran %q, said %q", code, b.changes(), out+errs)
			}
		})
	}
}

func TestRemove(t *testing.T) {
	mise := func(more string) func(b box) {
		return func(b box) {
			b.mise(more)
			b.shim("claude")
			b.write(b.root+"/active-claude", "claude-code\n")
		}
	}
	const unuses = `[ "$1" = unuse ] && @rm@ "$BOX/active-claude"`
	brew := func(b box) {
		b.link(b.program(b.root+"/brew/Cellar/claude/1/claude", ""), b.bin+"/claude")
		b.program("brew", `@rm@ "$BOX/bin/claude"`)
	}
	tests := []struct {
		name, answer string
		setup        func(b box)
		code         int
		ran          string
		says         string
		chosen       bool // claude stays the default
	}{
		{"not installed", "", func(box) {}, 0, "", "not installed", true},
		{"mise", "y\n", mise(unuses), 0, "mise unuse -g claude-code\n", "No default is chosen", false},
		{"a no", "n\n", mise(unuses), 1, "", "nothing was removed", true},
		{"just enter", "\n", mise(unuses), 1, "", "nothing was removed", true},
		{"end of input", "", mise(unuses), 1, "", "nothing was removed", true},
		{"mise fails", "y\n", mise("exit 1"), 1, "mise unuse -g claude-code\n", "exit status 1", true},
		{"still listed", "y\n", mise(""), 1, "mise unuse -g claude-code\n", "another mise configuration file", true},
		{"homebrew", "yes\n", brew, 0, "brew uninstall claude\n", "Logins, settings and data stay", false},
		{"another copy stays", "y\n", func(b box) { brew(b); b.program(b.homeBin+"/claude", "") }, 1, "brew uninstall claude\n", "removed from homebrew, but another copy", true},
		{"mise, a self copy stays", "y\n", func(b box) { mise(unuses)(b); b.program(b.homeBin+"/claude", "") }, 1, "mise unuse -g claude-code\n", "removed from mise, but another copy", true},
		{"nix", "", func(b box) {
			b.write(nixSelection, "")
			b.link(b.program(b.root+"/store/x/claude", ""), b.bin+"/claude")
			b.program("skein-ai", `@rm@ "$BOX/bin/claude"`)
		}, 0, "skein-ai remove claude\n", "No default is chosen", false},
		{"nix outside Skein", "", func(b box) {
			b.link(b.program(b.root+"/store/x/claude", ""), b.bin+"/claude")
			b.program("skein-ai", "")
		}, 1, "", "outside Skein", true},
		{"nix, a no", "", func(b box) {
			b.write(nixSelection, "")
			b.link(b.program(b.root+"/store/x/claude", ""), b.bin+"/claude")
			b.program("skein-ai", "exit 1")
		}, 1, "skein-ai remove claude\n", "exit status 1", true},
		{"own installer", "y\n", func(b box) { b.program(b.homeBin+"/claude", "") }, 1, "", "own installer", true},
		{"script", "y\n", func(b box) { b.program(b.homeBin+"/claude", "exit\nmise use -g claude") }, 1, "", "managed by script", true},
		{"system", "y\n", func(b box) { b.program("claude", "") }, 1, "", "package manager", true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b := newBox(t)
			test.setup(b)
			b.write(b.defaultPath, "claude\n")
			code, out, errs := b.core(test.answer, "remove", "claude")
			if code != test.code || b.changes() != test.ran || !strings.Contains(out+errs, test.says) {
				t.Errorf("code %d, ran %q, said %q", code, b.changes(), out+errs)
			}
			if chosen := b.read(b.defaultPath) == "claude\n"; chosen != test.chosen {
				t.Errorf("still the default: %v", chosen)
			}
		})
	}
}

func TestManageWrongUse(t *testing.T) {
	b := newBox(t)
	for _, args := range [][]string{{"install"}, {"update"}, {"remove"}, {"install", "vim"}, {"update", "vim"},
		{"remove", "claude", "codex"}, {"default", "claude", "codex"}} {
		if code, out, errs := b.core("", args...); code != exitUsage || out != "" || errs == "" {
			t.Errorf("%v: code %d, %q", args, code, out)
		}
	}
}

func TestLogin(t *testing.T) {
	tests := []struct {
		name, id string
		setup    func(b box)
		code     int
		ran      string
		says     string
	}{
		{"claude", "claude", func(b box) { b.program("claude", "") }, 0, "claude auth login\n", ""},
		{"codex", "codex", func(b box) { b.program("codex", "") }, 0, "codex login\n", ""},
		{"its exit code", "codex", func(b box) { b.program("codex", "exit 7") }, 7, "codex login\n", "exit status 7"},
		{"not installed", "claude", func(box) {}, 1, "", "skein-core install claude"},
		{"not supported", "pi", func(b box) { b.program("pi", "") }, 1, "", "does not know how to sign in"},
		{"unknown", "vim", func(box) {}, exitUsage, "", "no such agent"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			b := newBox(t)
			test.setup(b)
			code, out, errs := b.core("", "login", test.id)
			if code != test.code || b.changes() != test.ran || !strings.Contains(out+errs, test.says) {
				t.Errorf("code %d, ran %q, said %q", code, b.changes(), out+errs)
			}
		})
	}
}

func TestHintAfterInstall(t *testing.T) {
	for id, want := range map[string]bool{"claude": true, "codex": true, "pi": false} {
		b := newBox(t)
		b.mise(`printf '#!/bin/sh\n' >"$BOX/bin/` + id + `"; @chmod@ +x "$BOX/bin/` + id + `"`)
		code, out, errs := b.core("", "install", id)
		if code != 0 || strings.Contains(out, "skein-core login "+id) != want {
			t.Errorf("%s: code %d, said %q", id, code, out+errs)
		}
	}
}
