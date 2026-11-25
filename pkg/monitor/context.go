package monitor

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

// IntentDir is where a Claude Code hook leaves each session's latest Bash
// command description, one file per session named by its full id.
const IntentDir = ".local/state/claude-intent"

// intentFreshness bounds how old a session's description can be and still
// explain a request: past it, the session has likely moved on.
const intentFreshness = 10 * time.Minute

const reasonLimit = 120

// callerReason says why the caller is asking: BANKSHOT_REASON if it set one,
// else its Claude Code session's latest command description, if fresh.
func callerReason(explicit, session string) (reason, source string) {
	if r := clip(explicit); r != "" {
		return r, "env"
	}
	if session == "" || strings.ContainsAny(session, "/\\") {
		return "", ""
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", ""
	}
	path := filepath.Join(home, IntentDir, session)
	info, err := os.Stat(path)
	if err != nil || time.Since(info.ModTime()) > intentFreshness {
		return "", ""
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return "", ""
	}
	if r := clip(string(data)); r != "" {
		return r, "claude"
	}
	return "", ""
}

func clip(s string) string {
	s = strings.Join(strings.Fields(s), " ")
	if len(s) > reasonLimit {
		s = s[:reasonLimit-3] + "..."
	}
	return s
}

// rigTitles caches each rig's title, since a busy rig asks often and the
// title rarely changes.
var rigTitles = struct {
	sync.Mutex
	m map[string]rigTitleEntry
}{m: map[string]rigTitleEntry{}}

type rigTitleEntry struct {
	title string
	at    time.Time
}

const rigTitleTTL = 5 * time.Minute

// rigTitle asks rig for the human name of the rig at basedir. It runs `rig
// info` there rather than reading rig's files, since that JSON is rig's
// supported interface. Any failure leaves the title empty.
var rigTitle = func(id, basedir string) string {
	if basedir == "" {
		return ""
	}
	key := id + "\x00" + basedir
	rigTitles.Lock()
	if e, ok := rigTitles.m[key]; ok && time.Since(e.at) < rigTitleTTL {
		rigTitles.Unlock()
		return e.title
	}
	rigTitles.Unlock()

	title := ""
	if bin := rigBinary(); bin != "" {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, bin, "info", "--format=json")
		cmd.Dir = basedir
		if out, err := cmd.Output(); err == nil {
			var info struct {
				ID    string `json:"id"`
				Title string `json:"title"`
			}
			if json.Unmarshal(out, &info) == nil && info.ID == id {
				title = info.Title
			}
		}
	}
	rigTitles.Lock()
	rigTitles.m[key] = rigTitleEntry{title: title, at: time.Now()}
	rigTitles.Unlock()
	return title
}

// rigBinary finds rig on PATH, or in the user's Nix profiles, which a system
// service's PATH leaves out.
func rigBinary() string {
	if p, err := exec.LookPath("rig"); err == nil {
		return p
	}
	var candidates []string
	if u := os.Getenv("USER"); u != "" {
		candidates = append(candidates, "/etc/profiles/per-user/"+u+"/bin/rig")
	}
	if home, err := os.UserHomeDir(); err == nil {
		candidates = append(candidates, filepath.Join(home, ".nix-profile/bin/rig"))
	}
	for _, c := range candidates {
		if info, err := os.Stat(c); err == nil && !info.IsDir() {
			return c
		}
	}
	return ""
}

// describeAction names what a command line does, for the few callers worth
// naming: git over ssh, commit signing, and plain ssh. It returns "" for
// anything else.
func describeAction(args []string) string {
	if len(args) == 0 {
		return ""
	}
	switch filepath.Base(args[0]) {
	case "ssh":
		host, rest := sshDestination(args[1:])
		if host == "" {
			return ""
		}
		host = hostOnly(host)
		if len(rest) > 0 {
			switch {
			case strings.Contains(rest[0], "git-receive-pack"):
				return "git push to " + host + repoSuffix(rest)
			case strings.Contains(rest[0], "git-upload-pack"):
				return "git fetch from " + host + repoSuffix(rest)
			}
		}
		return "ssh to " + host
	case "ssh-keygen":
		for i, a := range args {
			if a == "-Y" && i+1 < len(args) && args[i+1] == "sign" {
				return "sign a commit"
			}
		}
	}
	return ""
}

// sshFlagsWithValue are ssh options that consume the next argument.
const sshFlagsWithValue = "BbcDEeFIiJLlmOopQRSWw"

// sshDestination returns ssh's destination argument and what follows it.
func sshDestination(args []string) (string, []string) {
	for i := 0; i < len(args); i++ {
		a := args[i]
		if strings.HasPrefix(a, "-") && len(a) > 1 {
			if len(a) == 2 && strings.ContainsRune(sshFlagsWithValue, rune(a[1])) {
				i++
			}
			continue
		}
		return a, args[i+1:]
	}
	return "", nil
}

func hostOnly(dest string) string {
	dest = strings.TrimPrefix(dest, "ssh://")
	if _, h, ok := strings.Cut(dest, "@"); ok {
		dest = h
	}
	if h, _, ok := strings.Cut(dest, ":"); ok {
		dest = h
	}
	return dest
}

// repoSuffix names the repository a git-*-pack command was given, as
// " (owner/repo)".
func repoSuffix(rest []string) string {
	cmd := strings.Join(rest, " ")
	_, repo, ok := strings.Cut(cmd, " ")
	if !ok {
		return ""
	}
	repo = strings.Trim(repo, `'" /`)
	repo = strings.TrimSuffix(repo, ".git")
	if repo == "" {
		return ""
	}
	return " (" + repo + ")"
}
