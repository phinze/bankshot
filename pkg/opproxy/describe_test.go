package opproxy

import "testing"

func TestDescribe(t *testing.T) {
	cases := []struct {
		args            []string
		summary, detail string
	}{
		{[]string{"read", "op://cli/github-token/credential"}, "read github-token", "vault cli · item github-token · field credential"},
		{[]string{"read", "--no-newline", "op://cli/github-token"}, "read github-token", "vault cli · item github-token"},
		{[]string{"item", "get", "github-token", "--vault", "cli", "--fields", "label=password"}, "item get github-token", "vault cli · item github-token · field password"},
		{[]string{"item", "get", "--vault=cli", "pypi", "--fields", "credential", "--reveal"}, "item get pypi", "vault cli · item pypi · field credential"},
		{[]string{"item", "list", "--vault", "cli"}, "item list", "vault cli"},
		{[]string{"whoami"}, "whoami", ""},
	}
	for _, c := range cases {
		s := Describe(c.args)
		if s.Summary() != c.summary || s.Detail() != c.detail {
			t.Errorf("Describe(%q) = %q / %q, want %q / %q", c.args, s.Summary(), s.Detail(), c.summary, c.detail)
		}
	}
	if Describe([]string{"read", "op://CLI/Token/x"}).Key() != Describe([]string{"item", "get", "token", "--vault", "cli", "--fields", "x"}).Key() {
		t.Error("the same secret asked two ways should share a history key")
	}
}
