package contract

import (
	"encoding/json"
	"errors"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"
)

func example(t *testing.T, kind string) string {
	t.Helper()
	data, err := os.ReadFile("testdata/" + kind + ".json")
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// roundTrip reads the example, writes it again and compares the two.
func roundTrip[T Record](t *testing.T) {
	var zero T
	kind := schemaOf(zero)
	t.Run(kind, func(t *testing.T) {
		text := example(t, kind)
		record, err := Read[T]([]byte(text))
		if err != nil {
			t.Fatal(err)
		}
		out, err := Write(record)
		if err != nil {
			t.Fatal(err)
		}
		var before, after any
		json.Unmarshal([]byte(text), &before)
		json.Unmarshal(out, &after)
		if !reflect.DeepEqual(before, after) {
			t.Errorf("changed on the way:\n%s", out)
		}
	})
}

func TestExamples(t *testing.T) {
	roundTrip[Agent](t)
	roundTrip[Task](t)
	roundTrip[Context](t)
	roundTrip[Result](t)
	roundTrip[Usage](t)
	roundTrip[AgentUsage](t)
}

func TestSchemasAndTypesAgree(t *testing.T) {
	for _, record := range []any{Agent{}, Task{}, Context{}, Result{}, Usage{}, AgentUsage{}} {
		kind := schemaOf(record)
		s, err := loadSchema(kind)
		if err != nil {
			t.Fatal(err)
		}
		if s.Dialect == "" || s.Description == "" {
			t.Errorf("%s: the schema does not say what it is", kind)
		}
		agree(t, kind, s, reflect.TypeOf(record))
	}
}

func agree(t *testing.T, at string, s *schema, typ reflect.Type) {
	t.Helper()
	seen := map[string]bool{}
	for i := range typ.NumField() {
		field := typ.Field(i)
		name, option, _ := strings.Cut(field.Tag.Get("json"), ",")
		seen[name] = true
		p := s.Properties[name]
		if p == nil {
			t.Errorf("%s.%s is not in the schema", at, name)
			continue
		}
		if required := slices.Contains(s.Required, name); required == (option != "") {
			t.Errorf("%s.%s: required is %v in the schema only", at, name, required)
		}
		kind := field.Type.Kind()
		if nullable := slices.Contains(p.Type, "null"); kind != reflect.Slice && nullable != (kind == reflect.Pointer) {
			t.Errorf("%s.%s: null is %v in the schema only", at, name, nullable)
		}
		if kind == reflect.Slice && field.Type.Elem().Kind() == reflect.Struct {
			agree(t, at+"."+name, p.Items, field.Type.Elem())
		}
	}
	for name := range s.Properties {
		if !seen[name] {
			t.Errorf("%s.%s is not in the type", at, name)
		}
	}
	for _, name := range s.Required {
		if !seen[name] {
			t.Errorf("%s requires %s, which it does not have", at, name)
		}
	}
}

func TestRefused(t *testing.T) {
	long := strings.Repeat("é", 501)
	item := `{ "path": "a.md", "line": 1, "date": null, "status": null, "extract": "a" }`
	tests := []struct{ kind, name, old, new, want string }{
		{"task", "broken JSON", `"t-1",`, `"t-1`, "not valid JSON"},
		{"task", "two values", "\n}\n", "\n} {}", "more than one JSON value"},
		{"task", "missing field", `"id": "t-1",`, ``, "must have id"},
		{"task", "empty objective", `"Why is the invoice export a spreadsheet?"`, `""`, "objective must not be empty"},
		{"task", "unknown mode", `"mode": "auto"`, `"mode": "secret"`, "mode must be one of auto, direct, assisted"},
		{"task", "null", `"unattended": true`, `"unattended": null`, "unattended must be boolean"},
		{"task", "other case", `"notes": "auto"`, `"notes": "auto", "Notes": "secret"`, "must spell notes in lower case"},
		{"agent", "guess", `"usage": "unknown"`, `"usage": "probably"`, "capabilities.usage must be one of yes, no, unknown"},
		{"agent", "boolean", `"usage": "unknown"`, `"usage": true`, "capabilities.usage must be one of yes, no, unknown"},
		{"agent", "guess in a new one", `"voice": "no"`, `"voice": "secret"`, "capabilities has a field that must be one of yes, no, unknown"},
		{"agent", "unknown owner", `"self"`, `"apt"`, "managed_by must be one of nix, mise, homebrew, self, script, unknown"},
		{"agent", "sign-in guess", `"signed_in": "yes"`, `"signed_in": "secret"`, "signed_in must be one of yes, no, unknown"},
		{"context", "line", `"line": 12`, `"line": 0`, "items[1].line must be at least 1"},
		{"context", "no source", `"path": "projects/shop/topics/exports.md", `, ``, "items[1] must have path"},
		{"context", "long extract", `Every export format is written by its own job`, long, "items[1].extract must have at most 500 characters"},
		{"context", "many items", `"items": [`, `"items": [` + strings.Repeat(item+",", 4), "items must have at most 5 items"},
		{"result", "status", `"partial"`, `"done"`, "status must be one of succeeded, partial, failed, cancelled, blocked"},
		{"result", "check without a source", `"passed": "yes", "source": "agent"`, `"passed": "yes"`, "checks[0] must have source"},
		{"result", "usage left out", `"models": null, `, ``, "usage must have models"},
		{"usage", "empty model", `"model-a"`, `""`, "models[0].model must not be empty"},
		{"usage", "negative", `"turns": 1`, `"turns": -1`, "turns must be at least 0"},
		{"usage", "text", `"turns": 1`, `"turns": "1"`, "turns must be integer or null"},
		{"usage", "fraction", `"turns": 1`, `"turns": 1.5`, "turns must be integer or null"},
		{"usage", "field left out", `"cache_write_tokens": null`, `"other": null`, "models[0] must have cache_write_tokens"},
	}
	for _, test := range tests {
		t.Run(test.kind+" "+test.name, func(t *testing.T) {
			text := example(t, test.kind)
			if strings.Count(text, test.old) != 1 {
				t.Fatalf("the example does not have %q once", test.old)
			}
			err := read(test.kind, strings.Replace(text, test.old, test.new, 1))
			if err == nil || err.Error() != test.kind+": "+test.want {
				t.Errorf("got %v, want %q", err, test.want)
			}
		})
	}
}

func read(kind, text string) (err error) {
	switch data := []byte(text); kind {
	case "agent":
		_, err = Read[Agent](data)
	case "task":
		_, err = Read[Task](data)
	case "context":
		_, err = Read[Context](data)
	case "result":
		_, err = Read[Result](data)
	case "usage":
		_, err = Read[Usage](data)
	case "agent-usage":
		_, err = Read[AgentUsage](data)
	}
	return err
}

func TestVersions(t *testing.T) {
	for _, kind := range []string{"agent", "task", "context", "result", "usage", "agent-usage"} {
		text := example(t, kind)
		// The first one is the record's own: a result also holds that of its usage
		newer := strings.Replace(text, `"schema_version": 1`, `"schema_version": 2`, 1)
		if err := read(kind, newer); !errors.Is(err, ErrVersion) {
			t.Errorf("%s of version 2: %v", kind, err)
		}
		if err := read(kind, strings.Replace(text, `"schema_version": 1,`, ``, 1)); err == nil {
			t.Errorf("%s without a version is read", kind)
		}
		added := strings.Replace(text, `"schema_version": 1`, `"schema_version": 1, "added_later": {"a": [1]}`, 1)
		if err := read(kind, added); err != nil {
			t.Errorf("%s with a new field: %v", kind, err)
		}
	}
}

func TestUnknownIsNotZero(t *testing.T) {
	usage, err := Read[Usage]([]byte(example(t, "usage")))
	if err != nil {
		t.Fatal(err)
	}
	m := usage.Models[0]
	if m.OutputTokens == nil || *m.OutputTokens != 0 || m.CacheWriteTokens != nil {
		t.Errorf("0 and null are not kept apart: %+v", m)
	}

	agent, err := Read[Agent]([]byte(example(t, "agent")))
	if err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]Answer{CanTask: Yes, "voice": No, CanUsage: Unknown, "never described": Unknown} {
		if got := agent.Can(name); got != want {
			t.Errorf("%s: %s, want %s", name, got, want)
		}
	}
}

func TestModelNobodyNamed(t *testing.T) {
	usage, err := Read[Usage]([]byte(strings.Replace(example(t, "usage"), `"model-a"`, `null`, 1)))
	if err != nil || usage.Models[0].Model != nil {
		t.Fatalf("%v: %+v", err, usage.Models)
	}
	if out, err := Write(usage); err != nil || !strings.Contains(string(out), `"model":null`) {
		t.Errorf("%v: %s", err, out)
	}
}

// An empty list says that there were none; without the list, nobody said.
func TestNoneIsNotUnreported(t *testing.T) {
	text := example(t, "result")
	reported, err := Read[Result]([]byte(text))
	if err != nil || reported.ChangedFiles == nil {
		t.Errorf("an empty list is lost: %v", err)
	}
	silent, err := Read[Result]([]byte(strings.Replace(text, `"changed_files": [],`, ``, 1)))
	if err != nil || silent.ChangedFiles != nil {
		t.Errorf("a missing list is not nil: %v", err)
	}
	out, err := Write(silent)
	if err != nil || strings.Contains(string(out), "changed_files") {
		t.Errorf("a missing list is written: %v", err)
	}
}

func TestWriteRefusesWhatReadWould(t *testing.T) {
	if _, err := Write(Task{SchemaVersion: Version, ID: "t-1", Folder: "/tmp", Mode: "auto", Notes: "auto"}); err == nil {
		t.Error("a task without an objective is written")
	}
	if _, err := Write(Context{SchemaVersion: Version, TaskID: "t-1", Outcome: "skip"}); err == nil {
		t.Error("a list that is null is written")
	}
}
