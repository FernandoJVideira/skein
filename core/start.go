package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strings"
	"syscall"

	"skein-core/contract"
)

// become replaces this program with the agent, which gets the terminal to itself. A variable for the tests.
var become = syscall.Exec

func runStart(args []string, stdout, stderr io.Writer) int {
	flags := flag.NewFlagSet("start", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	project := flags.String("project", "", "")
	noNotes := flags.Bool("no-notes", false, "")
	dryRun := flags.Bool("dry-run", false, "")
	if err := flags.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			fmt.Fprint(stdout, usage)
			return 0
		}
		fmt.Fprintf(stderr, "skein-core: %v\n%s", err, usage)
		return exitUsage
	}
	fail := func(code int, format string, a ...any) int {
		fmt.Fprintf(stderr, "skein-core: "+format+"\n", a...)
		return code
	}
	if flags.NArg() == 0 {
		return fail(exitUsage, "start needs an agent, such as claude")
	}
	id, rest := flags.Arg(0), flags.Args()[1:]
	if len(rest) > 1 {
		return fail(exitUsage, "give the task as one argument, in quotes")
	}
	objective := strings.TrimSpace(strings.Join(rest, ""))

	name := ""
	for _, k := range known {
		if k.id == id {
			name = k.name
		}
	}
	if name == "" {
		return fail(exitUsage, "no such agent: %s", id)
	}
	adapter, ok := adapters[id]
	if !ok {
		return fail(1, "starting %s is not supported yet. Start it yourself with: %s", name, id)
	}
	path, err := exec.LookPath(id)
	if err != nil {
		return fail(1, "%s is not installed", name)
	}
	folder, err := os.Getwd()
	if err != nil {
		return fail(1, "this folder cannot be read")
	}

	plan := struct {
		Task    json.RawMessage `json:"task"`    // null without a task
		Context json.RawMessage `json:"context"` // null when nobody looked
		Command []string        `json:"command"`
	}{Command: []string{path}}

	// Without a task there is nothing to look up. The agent does that itself once it has one.
	if objective != "" {
		agent := describe(id, name, path)
		if agent.Can(contract.CanTask) != contract.Yes {
			return fail(1, "the installed %s does not say that it can start with a task. Start it without one: %s", name, id)
		}
		task := contract.Task{
			SchemaVersion: contract.Version, ID: newID(), Objective: objective, Folder: folder, Project: *project,
			Mode: "direct", Notes: "auto",
		}
		notes := ""
		if *noNotes {
			task.Notes = "off"
		} else if agent.Can(contract.CanContext) != contract.Yes {
			task.Notes = "off"
			fmt.Fprintf(stderr, "skein-core: the installed %s does not say that it can take notes, so it starts without them\n", name)
		}
		if plan.Task, err = contract.Write(task); err != nil {
			return fail(1, "%v", err)
		}
		if task.Notes == "auto" {
			var found contract.Context
			found, plan.Context = findNotes(task)
			notes = notesText(found)
		}
		plan.Command = append(plan.Command, adapter.args(objective, notes)...)
	}

	if *dryRun {
		out := json.NewEncoder(stdout)
		out.SetEscapeHTML(false)
		out.SetIndent("", "  ")
		if err := out.Encode(plan); err != nil {
			return fail(1, "%v", err)
		}
		return 0
	}
	argv := append([]string{id}, plan.Command[1:]...)
	if err := become(path, argv, os.Environ()); err != nil {
		return fail(1, "%s did not start: %v", name, err)
	}
	return 0
}

func newID() string {
	b := make([]byte, 6)
	rand.Read(b)
	return "t-" + hex.EncodeToString(b)
}
