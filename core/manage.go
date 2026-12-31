package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// Variables for the tests. /etc/skein/selection exists only on Nix systems.
var (
	nixStore               = "/nix/store"
	nixSelection           = "/etc/skein/selection"
	input        io.Reader = os.Stdin
)

// misePackages are mise's names for the agents that it does not know by their id.
var misePackages = map[string]string{
	"omp":  "github:can1357/oh-my-pi",
	"ori":  "github:OpenRouterLabs/ori-releases",
	"agy":  "antigravity-cli",
	"muse": "http:muse[url=https://api.meta.ai/muse-launcher.sh,bin=muse,version_list_url=https://api.meta.ai/muse-code/channels/muse-stable,version_json_path=.version]",
}

func agentName(id string) string {
	for _, k := range known {
		if k.id == id {
			return k.name
		}
	}
	return ""
}

// findProgram returns what PATH would run for an agent, past the mise shims that would run nothing.
func findProgram(id string) (string, bool) {
	for _, dir := range filepath.SplitList(os.Getenv("PATH")) {
		if dir == "" {
			dir = "."
		}
		// Not filepath.Join: without a slash, LookPath would search the whole PATH.
		path, err := exec.LookPath(dir + string(os.PathSeparator) + id)
		if err != nil {
			continue
		}
		if !filepath.IsAbs(path) {
			return "", false // as exec.LookPath, which refuses a program found through a relative entry
		}
		if real := resolve(path); filepath.Base(real) == "mise" {
			if _, active := askMise(real, "which", id); !active {
				continue
			}
		}
		return path, true
	}
	return "", false
}

// askMise asks in this folder, not in a neutral one: the folder's settings decide what a shim runs.
func askMise(mise string, args ...string) (string, bool) {
	ctx, cancel := context.WithTimeout(context.Background(), askTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, mise, args...)
	cmd.WaitDelay = time.Second
	cmd.Env = append(os.Environ(), "MISE_AUTO_INSTALL=false", "MISE_EXEC_AUTO_INSTALL=false")
	out, err := cmd.Output()
	return strings.TrimSpace(string(out)), err == nil
}

func resolve(path string) string {
	if real, err := filepath.EvalSymlinks(path); err == nil {
		return real
	}
	return path
}

func within(path, dir string) bool {
	return strings.HasPrefix(path, resolve(dir)+string(os.PathSeparator))
}

// runtimes are the tools of mise that are never an agent, though npm, pip and so on put agents into them.
var runtimes = []string{"node", "bun", "deno", "python", "go", "rust", "ruby", "java"}

func isRuntime(tool string) bool { return slices.Contains(runtimes, strings.TrimPrefix(tool, "core:")) }

func miseInstalls() string {
	data := os.Getenv("MISE_DATA_DIR")
	if data == "" {
		base := os.Getenv("XDG_DATA_HOME")
		if base == "" {
			home, _ := os.UserHomeDir()
			base = filepath.Join(home, ".local", "share")
		}
		data = filepath.Join(base, "mise")
	}
	return filepath.Join(data, "installs")
}

// inRuntime reports whether the agent was put into a runtime that mise has, which makes it not mise's own.
func inRuntime(id, path string) bool {
	real := resolve(path)
	if filepath.Base(real) == "mise" {
		if tool, ok := askMise(real, "which", "--plugin", id); ok && isRuntime(tool) {
			return true
		}
		program, ok := askMise(real, "which", id)
		if !ok {
			return false
		}
		real = resolve(program)
	}
	rest, inside := strings.CutPrefix(real, resolve(miseInstalls())+string(os.PathSeparator))
	tool, _, _ := strings.Cut(rest, string(os.PathSeparator))
	return inside && isRuntime(tool)
}

// owner says who installed the program, and so who may update and remove it.
func owner(id, path string) string {
	real := resolve(path)
	home, _ := os.UserHomeDir()
	switch {
	case downloads(real):
		return "script"
	case filepath.Base(real) == "mise" || within(real, miseInstalls()):
		if inRuntime(id, path) {
			return "self"
		}
		return "mise"
	case within(real, nixStore):
		return "nix"
	case brewName(real) != "":
		return "homebrew"
	case home != "" && within(real, home):
		return "self"
	}
	return "unknown"
}

// brewName is the formula or cask that the program belongs to.
func brewName(real string) string {
	parts := strings.Split(real, "/")
	for i := 0; i+2 < len(parts); i++ {
		if parts[i] == "Cellar" || parts[i] == "Caskroom" {
			return parts[i+1]
		}
	}
	return ""
}

func defaultFile() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(home, ".config", "skein", "defaults", "agent"), nil
}

// readDefault returns "" when no agent is chosen.
func readDefault() (string, error) {
	file, err := defaultFile()
	if err != nil {
		return "", err
	}
	data, err := os.ReadFile(file)
	if errors.Is(err, fs.ErrNotExist) {
		return "", nil
	} else if err != nil {
		return "", err
	}
	line, _, _ := strings.Cut(string(data), "\n")
	id := strings.TrimSpace(line)
	if id != "" && agentName(id) == "" {
		return "", fmt.Errorf("%s names an unknown agent: %q. Choose again with: skein-core default <agent>", file, id)
	}
	return id, nil
}

// writeDefault chooses an agent, or none when id is "".
func writeDefault(id string) error {
	file, err := defaultFile()
	if err != nil {
		return err
	}
	if id == "" {
		if err := os.Remove(file); err != nil && !errors.Is(err, fs.ErrNotExist) {
			return err
		}
		return nil
	}
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(file), ".agent-*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	_, err = tmp.WriteString(id + "\n")
	if err := errors.Join(err, tmp.Chmod(0o644), tmp.Close()); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), file)
}

// manager is one of default, install, login, update and remove.
type manager struct {
	stdout, stderr io.Writer
}

func (m manager) fail(code int, format string, a ...any) int {
	fmt.Fprintf(m.stderr, "skein-core: "+format+"\n", a...)
	return code
}

func (m manager) say(format string, a ...any) { fmt.Fprintf(m.stdout, format+"\n", a...) }

// child runs another program in this terminal and returns its exit code, or 1 when it has none.
func (m manager) child(argv ...string) int {
	m.say("$ %s", strings.Join(argv, " "))
	// Ctrl-C goes to the child too. Wait for it, so that it can finish what it does about it.
	interrupted := make(chan os.Signal, 1)
	signal.Notify(interrupted, os.Interrupt)
	defer signal.Stop(interrupted)
	cmd := exec.Command(argv[0], argv[1:]...)
	cmd.Stdin, cmd.Stdout, cmd.Stderr = input, m.stdout, m.stderr
	if err := cmd.Run(); err != nil {
		code := 1
		if exit := (*exec.ExitError)(nil); errors.As(err, &exit) && exit.ExitCode() > 0 {
			code = exit.ExitCode()
		}
		return m.fail(code, "%s: %v", filepath.Base(argv[0]), err)
	}
	return 0
}

// tool runs a program that has to be in PATH.
func (m manager) tool(name string, args ...string) int {
	path, err := exec.LookPath(name)
	if err != nil {
		return m.fail(1, "%s is not installed", name)
	}
	return m.child(append([]string{path}, args...)...)
}

// skeinAI leaves agents from Nix to the program that changes the system's configuration.
func (m manager) skeinAI(args ...string) int {
	if path, err := exec.LookPath("skein-ai"); err == nil {
		return m.child(append([]string{path}, args...)...)
	}
	if path, err := exec.LookPath("skein-exec"); err == nil {
		return m.child(append([]string{path, "skein-ai"}, args...)...)
	}
	return m.fail(1, "neither skein-ai nor skein-exec is installed")
}

// readLine reads one byte at a time, so that nothing meant for the next program is taken. ok is false when the
// input ends before the line does, which answers nothing.
func (m manager) readLine() (answer string, ok bool) {
	var line []byte
	for b := make([]byte, 1); ; {
		if n, err := input.Read(b); n == 1 && b[0] == '\n' {
			return strings.ToLower(strings.TrimSpace(string(line))), true
		} else if n == 1 {
			line = append(line, b[0])
		} else if err != nil {
			m.say("")
			return "", false
		}
	}
}

func (m manager) confirm(question string) bool {
	fmt.Fprintf(m.stdout, "%s [y/N] ", question)
	answer, _ := m.readLine()
	return answer == "y" || answer == "yes"
}

// miseTool is the name under which mise has the program, which need not be the one Skein would install.
func miseTool(id, path string) string {
	mise := resolve(path)
	if filepath.Base(mise) != "mise" {
		var err error
		if mise, err = exec.LookPath("mise"); err != nil {
			mise = ""
		}
	}
	if mise != "" {
		if tool, ok := askMise(mise, "which", "--plugin", id); ok && tool != "" {
			return tool
		}
	}
	return misePackage(id)
}

func misePackage(id string) string {
	if pkg := misePackages[id]; pkg != "" {
		return pkg
	}
	return id
}

func runManage(command string, args []string, stdout, stderr io.Writer) int {
	m := manager{stdout, stderr}
	if slices.Contains(args, "-h") || slices.Contains(args, "--help") {
		fmt.Fprint(stdout, usage)
		return 0
	}
	if command == "default" && len(args) == 0 {
		id, err := readDefault()
		if err != nil {
			return m.fail(1, "%v", err)
		}
		if id != "" {
			m.say("%s", id)
		}
		return 0
	}
	if len(args) != 1 {
		return m.fail(exitUsage, "%s needs one agent, such as claude", command)
	}
	id := args[0]
	if command == "default" && id == "none" {
		if err := writeDefault(""); err != nil {
			return m.fail(1, "%v", err)
		}
		return 0
	}
	name := agentName(id)
	if name == "" {
		return m.fail(exitUsage, "no such agent: %s", id)
	}
	switch command {
	case "default":
		if _, found := findProgram(id); !found {
			return m.fail(1, "%s is not installed. Install it with: skein-core install %s", name, id)
		}
		if err := writeDefault(id); err != nil {
			return m.fail(1, "%v", err)
		}
		return 0
	case "install":
		return m.install(id, name)
	case "update":
		return m.update(id, name)
	case "login":
		return m.login(id, name)
	}
	return m.remove(id, name)
}

func nixManaged() bool {
	_, err := os.Stat(nixSelection)
	return err == nil
}

func (m manager) outsideSkein(name, path string) int {
	return m.fail(1, "nothing was changed. %s at %s was installed with Nix outside Skein: change it where you installed it", name, path)
}

func (m manager) install(id, name string) int {
	if path, found := findProgram(id); found {
		m.say("%s is already installed at %s, managed by %s. Nothing was changed.", name, path, owner(id, path))
		return 0
	}
	var code int
	if nixManaged() {
		code = m.skeinAI("install", id)
	} else {
		code = m.tool("mise", "use", "-g", misePackage(id))
	}
	if code != 0 {
		return code
	}
	if _, found := findProgram(id); !found {
		return m.fail(1, "%s is still not in PATH after installing it", name)
	}
	m.say("%s is installed. To make it your default agent: skein-core default %s", name, id)
	if adapters[id].login != nil {
		m.say("Sign in to it with skein-core login %s, now or later.", id)
	}
	return 0
}

// login leaves signing in to the agent itself: Skein never sees what is typed or kept.
func (m manager) login(id, name string) int {
	path, found := findProgram(id)
	if !found {
		return m.fail(1, "%s is not installed. Install it with: skein-core install %s", name, id)
	}
	args := adapters[id].login
	if args == nil {
		return m.fail(1, "Skein does not know how to sign in to %s. Start it instead: skein-core start %s", name, id)
	}
	return m.child(append([]string{path}, args...)...)
}

func (m manager) update(id, name string) int {
	path, found := findProgram(id)
	if !found {
		return m.fail(1, "%s is not installed", name)
	}
	switch owner(id, path) {
	case "nix":
		if !nixManaged() {
			return m.outsideSkein(name, path)
		}
		m.say("All agents from Nix update together.")
		return m.skeinAI("update")
	case "mise":
		tool := miseTool(id, path)
		if isRuntime(tool) {
			return m.fail(1, "nothing was changed. mise names %s for %s, which is a runtime and not the agent", tool, name)
		}
		return m.tool("mise", "upgrade", tool)
	case "homebrew":
		return m.tool("brew", "upgrade", brewName(resolve(path)))
	case "self":
		if id == "claude" || id == "codex" {
			return m.child(path, "update")
		}
		return m.fail(1, "%s at %s was installed by its own installer, which also updates it", name, path)
	case "script":
		m.say("%s is a script that fetches the newest version at each start: %s", name, path)
		return 0
	}
	return m.fail(1, "%s at %s belongs to the system. Update it with the system's package manager", name, path)
}

func (m manager) remove(id, name string) int {
	path, found := findProgram(id)
	if !found {
		m.say("%s is not installed.", name)
		return 0
	}
	who := owner(id, path)
	const kept = "Logins, settings and data stay."
	var code int
	switch who {
	case "nix":
		if !nixManaged() {
			return m.outsideSkein(name, path)
		}
		m.say(kept)
		code = m.skeinAI("remove", id) // it asks itself
	case "mise", "homebrew":
		program, verb, target := "brew", []string{"uninstall"}, brewName(resolve(path))
		if who == "mise" {
			program, verb, target = "mise", []string{"unuse", "-g"}, miseTool(id, path)
		}
		if who == "mise" && isRuntime(target) {
			return m.fail(1, "nothing was removed. mise names %s for %s, which is a runtime and not the agent", target, name)
		}
		m.say(kept)
		if !m.confirm(fmt.Sprintf("Remove %s (%s, managed by %s)?", name, target, who)) {
			return m.fail(1, "nothing was removed")
		}
		code = m.tool(program, append(verb, target)...)
	default:
		m.say(kept)
		why := map[string]string{
			"self":    "its own installer put it there",
			"script":  "it is a script that fetches the agent when it is run",
			"unknown": "it belongs to the system, so its package manager removes it",
		}[who]
		return m.fail(1, "nothing was removed. %s is at %s, managed by %s: %s", name, path, who, why)
	}
	if code != 0 {
		return code
	}
	if left, still := findProgram(id); still {
		other := owner(id, left)
		if other != who {
			return m.fail(1, "%s was removed from %s, but another copy is still found at %s, managed by %s", name, who, left, other)
		}
		hint := ""
		if who == "mise" {
			hint = ", for example in another mise configuration file"
		}
		return m.fail(1, "%s is still found at %s, managed by %s. It is still listed there%s", name, left, who, hint)
	}
	if chosen, err := readDefault(); err == nil && chosen == id {
		if err := writeDefault(""); err != nil {
			return m.fail(1, "%v", err)
		}
		m.say("%s was your default agent. No default is chosen now.", name)
	}
	return 0
}
