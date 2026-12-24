package contract

import (
	"bytes"
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"slices"
	"strings"
	"unicode/utf8"
)

//go:embed schemas/*.schema.json
var schemaFiles embed.FS

// schema is the part of JSON Schema that the contracts use. Loading one that uses anything else fails,
// so that no rule is silently left unchecked.
type schema struct {
	Dialect     string             `json:"$schema"`
	Ref         string             `json:"$ref"`
	Title       string             `json:"title"`
	Description string             `json:"description"`
	Type        types              `json:"type"`
	Const       *int64             `json:"const"`
	Enum        []string           `json:"enum"`
	Required    []string           `json:"required"`
	Properties  map[string]*schema `json:"properties"`
	Additional  *schema            `json:"additionalProperties"`
	Items       *schema            `json:"items"`
	MaxItems    *int               `json:"maxItems"`
	MinLength   *int               `json:"minLength"`
	MaxLength   *int               `json:"maxLength"`
	Minimum     *float64           `json:"minimum"`
}

// types is one type name or a list of them.
type types []string

func (t *types) UnmarshalJSON(data []byte) error {
	if data[0] == '[' {
		return json.Unmarshal(data, (*[]string)(t))
	}
	*t = types{""}
	return json.Unmarshal(data, &(*t)[0])
}

func loadSchema(kind string) (*schema, error) {
	data, err := schemaFiles.ReadFile("schemas/" + kind + ".schema.json")
	if err != nil {
		return nil, err
	}
	s := new(schema)
	d := json.NewDecoder(bytes.NewReader(data))
	d.DisallowUnknownFields()
	if err := d.Decode(s); err != nil {
		return nil, fmt.Errorf("schema %s: %w", kind, err)
	}
	return s, nil
}

func validate(kind string, data []byte) error {
	s, err := loadSchema(kind)
	if err != nil {
		return err
	}
	d := json.NewDecoder(bytes.NewReader(data))
	d.UseNumber()
	var value any
	if err := d.Decode(&value); err != nil {
		return errors.New("not valid JSON")
	}
	if _, err := d.Token(); err != io.EOF {
		return errors.New("more than one JSON value")
	}
	// Another version may differ in anything, so say that instead of listing its fields as mistakes
	if record, ok := value.(map[string]any); ok {
		if version, ok := record["schema_version"]; ok && s.Properties["schema_version"].check("", version) != nil {
			return ErrVersion
		}
	}
	return s.check("", value)
}

// check returns the first problem of value, which stands at path.
func (s *schema) check(path string, value any) error {
	if s.Ref != "" {
		target, err := loadSchema(strings.TrimSuffix(s.Ref, ".schema.json"))
		if err != nil {
			return err
		}
		return target.check(path, value)
	}
	fail := func(format string, args ...any) error {
		return errors.New(strings.TrimPrefix(path+" "+fmt.Sprintf(format, args...), " "))
	}

	if len(s.Type) > 0 && !slices.ContainsFunc(s.Type, func(t string) bool { return isType(t, value) }) {
		return fail("must be %s", strings.Join(s.Type, " or "))
	}
	if s.Const != nil {
		if n, ok := value.(json.Number); !ok || n.String() != fmt.Sprint(*s.Const) {
			return fail("must be %d", *s.Const)
		}
	}
	if s.Enum != nil {
		if text, ok := value.(string); !ok || !slices.Contains(s.Enum, text) {
			return fail("must be one of %s", strings.Join(s.Enum, ", "))
		}
	}

	switch v := value.(type) {
	case string:
		length := utf8.RuneCountInString(v)
		if s.MinLength != nil && length < *s.MinLength {
			return fail("must not be empty")
		}
		if s.MaxLength != nil && length > *s.MaxLength {
			return fail("must have at most %d characters", *s.MaxLength)
		}
	case json.Number:
		if n, err := v.Float64(); s.Minimum != nil && (err != nil || n < *s.Minimum) {
			return fail("must be at least %v", *s.Minimum)
		}
	case []any:
		if s.MaxItems != nil && len(v) > *s.MaxItems {
			return fail("must have at most %d items", *s.MaxItems)
		}
		for i, item := range v {
			if s.Items == nil {
				break
			}
			if err := s.Items.check(fmt.Sprintf("%s[%d]", path, i), item); err != nil {
				return err
			}
		}
	case map[string]any:
		for _, name := range s.Required {
			if _, ok := v[name]; !ok {
				return fail("must have %s", name)
			}
		}
		for _, name := range slices.Sorted(maps.Keys(v)) {
			field, at := s.Properties[name], strings.TrimPrefix(path+"."+name, ".")
			if field == nil {
				// Go would read Mode as mode, and so take a value that was never checked
				for known := range s.Properties {
					if strings.EqualFold(known, name) {
						return fail("must spell %s in lower case", known)
					}
				}
				field, at = s.Additional, strings.TrimPrefix(path+" has a field that", " ")
			}
			if field == nil {
				continue // a newer writer may add fields
			}
			if err := field.check(at, v[name]); err != nil {
				return err
			}
		}
	}
	return nil
}

func isType(name string, value any) bool {
	switch v := value.(type) {
	case nil:
		return name == "null"
	case bool:
		return name == "boolean"
	case string:
		return name == "string"
	case json.Number:
		_, err := v.Int64()
		return name == "number" || name == "integer" && err == nil
	case []any:
		return name == "array"
	default:
		return name == "object"
	}
}
