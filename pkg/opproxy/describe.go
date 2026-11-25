package opproxy

import (
	"strings"
)

// Subject is what a proxied op request touches, parsed out of its arguments
// so a person can read it at a glance instead of a truncated argv.
type Subject struct {
	Action string // "read", "item get", "item list", "whoami", ...
	Vault  string
	Item   string
	Field  string
}

// Describe parses args into a Subject. It understands op:// references
// (op://Vault/Item[/Field]) and `item get ITEM --vault V --fields F`; for
// anything else it fills in what it can.
func Describe(args []string) Subject {
	s := Subject{Action: parseSubcommand(args), Vault: parseVault(args)}
	for _, arg := range args {
		if strings.HasPrefix(arg, "op://") {
			parts := strings.SplitN(strings.TrimPrefix(arg, "op://"), "/", 3)
			if len(parts) >= 2 {
				s.Item = parts[1]
			}
			if len(parts) == 3 {
				s.Field = parts[2]
			}
			return s
		}
	}
	if s.Action == "item get" {
		s.Item = positionalAfter(args, 2)
		s.Field = flagValue(args, "--fields")
		// --fields label=password names the field by label.
		s.Field = strings.TrimPrefix(s.Field, "label=")
	}
	return s
}

// Summary is a short headline: "read github-token", "item list".
func (s Subject) Summary() string {
	if s.Item == "" {
		return s.Action
	}
	return s.Action + " " + s.Item
}

// Detail spells out where the request reaches: "vault cli · item
// github-token · field credential".
func (s Subject) Detail() string {
	var parts []string
	if s.Vault != "" {
		parts = append(parts, "vault "+s.Vault)
	}
	if s.Item != "" {
		parts = append(parts, "item "+s.Item)
	}
	if s.Field != "" {
		parts = append(parts, "field "+s.Field)
	}
	return strings.Join(parts, " · ")
}

// Key identifies the secret for history, ignoring how it was asked for.
func (s Subject) Key() string {
	return strings.ToLower(s.Vault + "/" + s.Item + "/" + s.Field)
}

// positionalAfter returns the positional (non-flag) argument at index n,
// skipping the values of flags that take one.
func positionalAfter(args []string, n int) string {
	i := 0
	for j := 0; j < len(args); j++ {
		arg := args[j]
		if strings.HasPrefix(arg, "-") {
			if !strings.Contains(arg, "=") && takesValue(arg) {
				j++
			}
			continue
		}
		if i == n {
			return arg
		}
		i++
	}
	return ""
}

func takesValue(flag string) bool {
	switch flag {
	case "--vault", "--fields", "--account", "--format":
		return true
	}
	return false
}

func flagValue(args []string, name string) string {
	for i, arg := range args {
		if arg == name && i+1 < len(args) {
			return args[i+1]
		}
		if strings.HasPrefix(arg, name+"=") {
			return strings.TrimPrefix(arg, name+"=")
		}
	}
	return ""
}
