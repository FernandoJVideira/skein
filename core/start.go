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
	"strings"
	"syscall"

	"skein-core/contract"
)

// become replaces this program with the agent, which gets the terminal to itself. A variable for the tests.
var become = syscall.Exec

// runStart does both `start`, a conversation, and `run`, a task without one.
func runStart(command string, args []string, stdout, stderr io.Writer) int {
	unattended := command == "run"
	flags := flag.NewFlagSet(command, flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	project := flags.String("project", "", "")
	noNotes := flags.Bool("no-notes", false, "")
	dryRun := flags.Bool("dry-run", false, "")
	assist := flags.Bool("assist", false, "")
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
	// Before the default agent is read, so that no other complaint comes first
	if *assist && !unattended && strings.TrimSpace(flags.Arg(1)) == "" {
		return fail(exitUsage, "--assist needs a task")
	}
	var id string
	var rest []string
	if flags.NArg() > 0 {
		id, rest = flags.Arg(0), flags.Args()[1:]
	} else if unattended {
		return fail(exitUsage, "%s needs an agent, such as claude", command)
	} else {
		chosen, err := readDefault()
		if err != nil {
			return fail(1, "%v", err)
		}
		if chosen == "" {
			return fail(1, "no default agent. Name one, or choose one with: skein-core default <agent>")
		}
		id = chosen
	}
	if len(rest) > 1 {
		return fail(exitUsage, "give the task as one argument, in quotes")
	}
	objective := strings.TrimSpace(strings.Join(rest, ""))
	if unattended && objective == "" {
		return fail(exitUsage, "run needs a task")
	}

	name := agentName(id)
	if name == "" {
		return fail(exitUsage, "no such agent: %s", id)
	}
	adapter := adapters[id]
	if unattended && adapter.unattendedArgs == nil {
		return fail(1, "%s without a conversation is not supported yet", name)
	}
	if objective != "" && adapter.args == nil {
		return fail(1, "%s cannot start with a task and still ask before it acts. Start it without one", name)
	}
	path, found := findProgram(id)
	if !found {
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
	}{Command: append([]string{path}, adapter.always...)}
	var task contract.Task

	// Without a task there is nothing to look up. The agent does that itself once it has one.
	if objective != "" {
		agent := describe(id, name, path)
		if unattended && agent.Can(contract.CanUnattended) != contract.Yes {
			return fail(1, "the installed %s does not say that it can work without a conversation. Use: skein-core start %s", name, id)
		}
		task = contract.Task{
			SchemaVersion: contract.Version, ID: newID(), Objective: objective, Folder: folder, Project: *project,
			Mode: "direct", Unattended: unattended, Notes: "auto",
		}
		notes := ""
		if *noNotes {
			task.Notes = "off"
		} else if agent.Can(contract.CanContext) != contract.Yes {
			task.Notes = "off"
			fmt.Fprintf(stderr, "skein-core: Skein does not know that this %s can take notes, so it starts without them\n", name)
		}
		if *assist {
			if adapter.helper != nil && agent.Can(contract.CanSubagents) == contract.Yes {
				task.Mode = "assisted"
				plan.Command = append(plan.Command, adapter.helper...)
			} else {
				fmt.Fprintf(stderr, "skein-core: Skein does not know that this %s can have a helper, so it works alone\n", name)
			}
		}
		if plan.Task, err = contract.Write(task); err != nil {
			return fail(1, "%v", err)
		}
		if task.Notes == "auto" {
			var found contract.Context
			found, plan.Context = findNotes(task)
			notes = notesText(found)
		}
		with := adapter.args(objective, notes)
		if unattended {
			with = adapter.unattendedArgs(objective, notes)
		}
		plan.Command = append(plan.Command, with...)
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
	if unattended {
		result, err := runTask(task, id, adapter, plan.Command, stderr)
		if err != nil {
			return fail(1, "%s did not start: %v", name, err)
		}
		// Added here, after the agent's report, which may replace what was there
		if *assist && task.Mode != "assisted" {
			result.Limitations = append(result.Limitations, "no helper: the agent worked alone")
		}
		record, err := contract.Write(result)
		if err != nil {
			return fail(1, "%v", err)
		}
		fmt.Fprintf(stdout, "%s\n", record)
		switch result.Status {
		case "succeeded":
			return 0
		case "partial":
			return exitPartial
		}
		return 1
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
