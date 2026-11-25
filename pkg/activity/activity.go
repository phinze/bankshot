// Package activity remembers recent requests that acted as the user on this
// machine (1Password reads, ssh agent signs), so a notification can say
// whether a request is routine or new, and `bankshot activity` can show what
// happened after the toasts are gone. It lives in memory only: "first time"
// means first since the daemon started, within the last Capacity requests.
package activity

import (
	"fmt"
	"sync"
	"time"
)

// Capacity is how many requests the log keeps.
const Capacity = 500

// Entry is one request.
type Entry struct {
	ID         int
	Time       time.Time
	Kind       string // "op" or "agent"
	Caller     string // who asked, as one line
	CallerKey  string // groups a caller's requests: the rig, else node and process chain
	Subject    string // what it touched, as one line
	SubjectKey string
	Outcome    string // "", "ok", "exit 1", "sign requested", "error: ..."
	Duration   time.Duration
}

// Log is a fixed-size, concurrency-safe ring of entries.
type Log struct {
	mu      sync.Mutex
	entries []Entry
	next    int
	now     func() time.Time
}

// New returns an empty log.
func New() *Log { return &Log{now: time.Now} }

// Add records a request and returns its ID, for Finish.
func (l *Log) Add(e Entry) int {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.next++
	e.ID = l.next
	if e.Time.IsZero() {
		e.Time = l.now()
	}
	l.entries = append(l.entries, e)
	if len(l.entries) > Capacity {
		l.entries = l.entries[len(l.entries)-Capacity:]
	}
	return e.ID
}

// Finish records how a request ended.
func (l *Log) Finish(id int, outcome string, d time.Duration) {
	l.mu.Lock()
	defer l.mu.Unlock()
	for i := len(l.entries) - 1; i >= 0; i-- {
		if l.entries[i].ID == id {
			l.entries[i].Outcome = outcome
			l.entries[i].Duration = d
			return
		}
	}
}

// Recent returns up to n entries, newest last.
func (l *Log) Recent(n int) []Entry {
	l.mu.Lock()
	defer l.mu.Unlock()
	if n <= 0 || n > len(l.entries) {
		n = len(l.entries)
	}
	out := make([]Entry, n)
	copy(out, l.entries[len(l.entries)-n:])
	return out
}

// Novelty describes how familiar a request is from this caller, judged by
// the entries before it: "First time", or "Seen 3×, last 08:14".
func (l *Log) Novelty(kind, callerKey, subjectKey string) string {
	l.mu.Lock()
	defer l.mu.Unlock()
	count := 0
	var last time.Time
	for _, e := range l.entries {
		if e.Kind == kind && e.CallerKey == callerKey && e.SubjectKey == subjectKey {
			count++
			last = e.Time
		}
	}
	if count == 0 {
		return "First time"
	}
	return fmt.Sprintf("Seen %d×, last %s", count, last.Local().Format("15:04"))
}
