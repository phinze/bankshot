package activity

import (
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
