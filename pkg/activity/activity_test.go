package activity

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestNoveltyAndFinish(t *testing.T) {
	l := New()
	at := time.Date(2026, 11, 25, 8, 14, 0, 0, time.Local)
	l.now = func() time.Time { return at }

	if got := l.Novelty("op", "rig a", "cli/token/"); got != "First time" {
		t.Errorf("empty log: %q", got)
	}
	id := l.Add(Entry{Kind: "op", CallerKey: "rig a", SubjectKey: "cli/token/"})
	l.Add(Entry{Kind: "op", CallerKey: "rig b", SubjectKey: "cli/token/"})
	l.Add(Entry{Kind: "agent", CallerKey: "rig a", SubjectKey: "cli/token/"})
	if got := l.Novelty("op", "rig a", "cli/token/"); got != "Seen 1×, last 08:14" {
		t.Errorf("after one: %q", got)
	}
	if got := l.Novelty("op", "rig a", "cli/other/"); !strings.HasPrefix(got, "First time") {
		t.Errorf("other secret: %q", got)
	}

	l.Finish(id, "ok", 2*time.Second)
	if e := l.Recent(0)[0]; e.Outcome != "ok" || e.Duration != 2*time.Second {
		t.Errorf("finish not recorded: %+v", e)
	}
}

func TestCapacity(t *testing.T) {
	l := New()
	for i := 0; i < Capacity+10; i++ {
		l.Add(Entry{Kind: "op"})
	}
	recent := l.Recent(0)
	if len(recent) != Capacity || recent[len(recent)-1].ID != Capacity+10 {
		t.Errorf("got %d entries ending at %d", len(recent), recent[len(recent)-1].ID)
	}
	if len(l.Recent(5)) != 5 {
		t.Error("Recent(5) should return 5")
	}
}

func TestPersistSurvivesRestart(t *testing.T) {
	path := filepath.Join(t.TempDir(), "sub", "activity.jsonl")

	l := New()
	if err := l.Open(path); err != nil {
		t.Fatal(err)
	}
	id := l.Add(Entry{Kind: "op", CallerKey: "rig a", SubjectKey: "cli/token/", RigTitle: "mac sync app"})
	l.Add(Entry{Kind: "agent", CallerKey: "rig a"})
	l.Finish(id, "ok", time.Second)
	if err := l.Close(); err != nil {
		t.Fatal(err)
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o600 {
		t.Fatalf("file should be private: %v %v", info, err)
	}

	l2 := New()
	if err := l2.Open(path); err != nil {
		t.Fatal(err)
	}
	defer func() { _ = l2.Close() }()
	got := l2.Recent(0)
	if len(got) != 2 || got[0].Outcome != "ok" || got[0].Duration != time.Second || got[0].RigTitle != "mac sync app" {
		t.Fatalf("reloaded entries wrong: %+v", got)
	}
	if !strings.HasPrefix(l2.Novelty("op", "rig a", "cli/token/"), "Seen 1×") {
		t.Error("novelty should survive a restart")
	}
	if next := l2.Add(Entry{Kind: "op"}); next != 3 {
		t.Errorf("IDs should keep growing across restarts, got %d", next)
	}
}

func TestPersistCompactsAndSkipsJunk(t *testing.T) {
	path := filepath.Join(t.TempDir(), "activity.jsonl")
	if err := os.WriteFile(path, []byte("not json\n{\"id\":0}\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	l := New()
	if err := l.Open(path); err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 3*Capacity; i++ {
		id := l.Add(Entry{Kind: "op"})
		l.Finish(id, "ok", 0)
	}
	_ = l.Close()

	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if n := strings.Count(string(data), "\n"); n > 2*Capacity+1 {
		t.Errorf("file should be compacted, has %d lines", n)
	}
	l2 := New()
	if err := l2.Open(path); err != nil {
		t.Fatal(err)
	}
	got := l2.Recent(0)
	if len(got) != Capacity || got[len(got)-1].ID != 3*Capacity || got[len(got)-1].Outcome != "ok" {
		t.Errorf("after compaction: %d entries, last %+v", len(got), got[len(got)-1])
	}
}

func TestNoveltyNamesAnEarlierDay(t *testing.T) {
	l := New()
	now := time.Date(2026, 11, 28, 9, 0, 0, 0, time.Local)
	l.now = func() time.Time { return now }
	l.Add(Entry{Kind: "op", CallerKey: "k", SubjectKey: "s", Time: now.AddDate(0, 0, -3)})
	if got := l.Novelty("op", "k", "s"); got != "Seen 1×, last Nov 25 09:00" {
		t.Errorf("got %q", got)
	}
}
