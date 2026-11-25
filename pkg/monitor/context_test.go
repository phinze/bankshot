package monitor

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestDescribeAction(t *testing.T) {
	cases := map[string][]string{
		"git push to github.com (phinze/nix-config)": {"ssh", "-o", "SendEnv=GIT_PROTOCOL", "git@github.com", "git-receive-pack 'phinze/nix-config.git'"},
		"git fetch from github.com (phinze/rig)":     {"/nix/store/x-openssh/bin/ssh", "-x", "git@github.com", "git-upload-pack", "'/phinze/rig.git'"},
		"ssh to homegate":                            {"ssh", "-p", "2222", "phinze@homegate"},
		"sign a commit":                              {"ssh-keygen", "-Y", "sign", "-n", "git", "-f", "/tmp/key"},
		"":                                           {"double-agent", "--fallback", "/x"},
	}
	for want, args := range cases {
		if got := describeAction(args); got != want {
			t.Errorf("describeAction(%q) = %q, want %q", args, got, want)
		}
	}
}

func TestCallerReason(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)

	if r, src := callerReason("  Push step 1\n to main ", "abc"); r != "Push step 1 to main" || src != "env" {
		t.Errorf("explicit reason = %q, %q", r, src)
	}
	if r, _ := callerReason("", "abc"); r != "" {
		t.Errorf("no intent file should mean no reason, got %q", r)
	}

	dir := filepath.Join(home, IntentDir)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(dir, "abc")
	if err := os.WriteFile(path, []byte("Run the sync tests\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if r, src := callerReason("", "abc"); r != "Run the sync tests" || src != "claude" {
		t.Errorf("session intent = %q, %q", r, src)
	}
	stale := time.Now().Add(-time.Hour)
	if err := os.Chtimes(path, stale, stale); err != nil {
		t.Fatal(err)
	}
	if r, _ := callerReason("", "abc"); r != "" {
		t.Errorf("stale intent should be ignored, got %q", r)
	}
	if r, _ := callerReason("", "../abc"); r != "" {
		t.Errorf("a session id with a slash must not reach the filesystem, got %q", r)
	}
}
