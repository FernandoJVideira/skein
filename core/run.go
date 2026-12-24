package main

import (
	"context"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"syscall"
	"time"

	"skein-core/contract"
)

// stopWait is how long an agent may take to end after it was asked to. A variable for the tests.
var stopWait = 10 * time.Second

// runTask lets the agent work and returns how it ended. It fails only when the agent did not start.
func runTask(task contract.Task, id string, agent adapter, command []string, stderr io.Writer) (contract.Result, error) {
	result := contract.Result{
		SchemaVersion: contract.Version, TaskID: task.ID, Agent: id, Status: "failed", Limitations: []string{},
		Usage: contract.Usage{SchemaVersion: contract.Version, TaskID: task.ID, CostBasis: "unknown"},
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	cmd := exec.CommandContext(ctx, command[0], command[1:]...)
	cmd.Dir = task.Folder
	cmd.Stderr = stderr
	cmd.Cancel = func() error { return cmd.Process.Signal(os.Interrupt) } // the agent can still clean up
	cmd.WaitDelay = stopWait
	output, err := cmd.Output()
	if cmd.Process == nil {
		return result, err
	}

	if !agent.report(output, &result) {
		result.Limitations = append(result.Limitations, "the agent gave no result that could be read")
	} else if err != nil && result.Status != "failed" {
		result.Status = "failed"
		result.Limitations = append(result.Limitations, "the agent ended with an error")
	}
	if ctx.Err() != nil {
		result.Status = "cancelled"
	}
	if result.Usage.Models == nil {
		result.Limitations = append(result.Limitations, "the agent did not report its usage")
	}
	return result, nil
}
