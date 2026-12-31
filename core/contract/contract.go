// Package contract holds the records that Skein AI Core exchanges with agents and with Skein's interfaces.
// The JSON Schemas in schemas/ are the definition, for programs in any language. The types here follow
// them, and a test keeps the two the same.
package contract

import (
	"encoding/json"
	"errors"
	"fmt"
)

// Version goes into every record. It changes when a field is removed or changes its meaning, not when
// an optional one is added: readers ignore fields they do not know.
const Version = 1

// ErrVersion means that a record was written for another version of the contract.
var ErrVersion = errors.New("unsupported schema_version")

// Answer is yes, no or unknown.
type Answer string

const (
	Yes     Answer = "yes"
	No      Answer = "no"
	Unknown Answer = "unknown"
)

// The capabilities the Core asks about.
const (
	CanTask       = "task"
	CanContext    = "context"
	CanUnattended = "unattended"
	CanUsage      = "usage"
	CanSubagents  = "subagents"
)

type Agent struct {
	SchemaVersion int               `json:"schema_version"`
	ID            string            `json:"id"`
	Name          string            `json:"name"`
	Version       *string           `json:"version"`
	Installed     Answer            `json:"installed,omitempty"`
	ManagedBy     string            `json:"managed_by,omitempty"`
	SignedIn      Answer            `json:"signed_in,omitempty"`
	Capabilities  map[string]Answer `json:"capabilities"`
}

// Can answers unknown for a capability nobody described.
func (a Agent) Can(name string) Answer {
	if c := a.Capabilities[name]; c != "" {
		return c
	}
	return Unknown
}

type Task struct {
	SchemaVersion  int      `json:"schema_version"`
	ID             string   `json:"id"`
	Objective      string   `json:"objective"`
	Constraints    []string `json:"constraints,omitzero"`
	ExpectedOutput string   `json:"expected_output,omitempty"`
	Folder         string   `json:"folder"`
	Project        string   `json:"project,omitempty"`
	Mode           string   `json:"mode"`
	Unattended     bool     `json:"unattended"`
	Notes          string   `json:"notes"`
}

type Context struct {
	SchemaVersion int           `json:"schema_version"`
	TaskID        string        `json:"task_id"`
	Outcome       string        `json:"outcome"`
	Root          string        `json:"root,omitempty"`
	Items         []ContextItem `json:"items"`
}

type ContextItem struct {
	Path    string  `json:"path"`
	Line    int     `json:"line"`
	Date    *string `json:"date"`
	Status  *string `json:"status"`
	Extract string  `json:"extract"`
}

type Result struct {
	SchemaVersion int      `json:"schema_version"`
	TaskID        string   `json:"task_id"`
	Agent         string   `json:"agent"`
	Status        string   `json:"status"`
	Summary       string   `json:"summary"`
	ChangedFiles  []string `json:"changed_files,omitzero"` // nil when nobody reported them
	Checks        []Check  `json:"checks,omitzero"`        // the same
	Limitations   []string `json:"limitations"`
	Usage         Usage    `json:"usage"`
}

// Check is a test or another check. Source tells a claim of the agent from what the Core saw.
type Check struct {
	Name   string `json:"name"`
	Passed Answer `json:"passed"`
	Source string `json:"source"`
}

// Usage has a nil for everything the agent did not report.
type Usage struct {
	SchemaVersion int          `json:"schema_version"`
	TaskID        string       `json:"task_id"`
	Models        []ModelUsage `json:"models"`
	CostUSD       *float64     `json:"cost_usd"`
	CostBasis     string       `json:"cost_basis"`
	DurationMS    *int64       `json:"duration_ms"`
	Turns         *int64       `json:"turns"`
}

type ModelUsage struct {
	Model            *string `json:"model"`
	Provider         *string `json:"provider"`
	InputTokens      *int64  `json:"input_tokens"`
	OutputTokens     *int64  `json:"output_tokens"`
	CacheReadTokens  *int64  `json:"cache_read_tokens"`
	CacheWriteTokens *int64  `json:"cache_write_tokens"`
}

// AgentUsage is what one agent used in the last days, over every task, and how far its limits are.
// A nil list of days or models is unknown, and UsageUnknown says why.
type AgentUsage struct {
	SchemaVersion int           `json:"schema_version"`
	ID            string        `json:"id"`
	Name          string        `json:"name"`
	Plan          *string       `json:"plan"`
	Limits        []UsageLimit  `json:"limits"`
	LimitsUnknown *string       `json:"limits_unknown"`
	Days          []DayTokens   `json:"days"`
	Models        []ModelTokens `json:"models"`
	UsageUnknown  *string       `json:"usage_unknown"`
}

// UsageLimit is one window of a rate limit.
type UsageLimit struct {
	WindowMinutes *int64  `json:"window_minutes"`
	UsedPercent   float64 `json:"used_percent"`
	ResetsAt      int64   `json:"resets_at"`
}

type DayTokens struct {
	Date   string `json:"date"`
	Tokens int64  `json:"tokens"`
}

type ModelTokens struct {
	Name   *string `json:"name"`
	Tokens int64   `json:"tokens"`
}

// Record is any of the contracts.
type Record interface {
	Agent | Task | Context | Result | Usage | AgentUsage
}

func schemaOf(record any) string {
	switch record.(type) {
	case Agent:
		return "agent"
	case Task:
		return "task"
	case Context:
		return "context"
	case Result:
		return "result"
	case AgentUsage:
		return "agent-usage"
	default:
		return "usage"
	}
}

// Read checks a record against its schema and returns it. Errors name the field and never its value,
// which may be private.
func Read[T Record](data []byte) (T, error) {
	var record, none T
	kind := schemaOf(record)
	if err := validate(kind, data); err != nil {
		return none, fmt.Errorf("%s: %w", kind, err)
	}
	if err := json.Unmarshal(data, &record); err != nil {
		return none, fmt.Errorf("%s: does not fit the contract", kind)
	}
	return record, nil
}

// Write returns the record as JSON, or an error when it breaks its own schema.
func Write[T Record](record T) ([]byte, error) {
	kind := schemaOf(record)
	data, err := json.Marshal(record)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", kind, err)
	}
	if err := validate(kind, data); err != nil {
		return nil, fmt.Errorf("%s: %w", kind, err)
	}
	return data, nil
}
