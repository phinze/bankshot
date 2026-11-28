// Package activity remembers recent requests that acted as the user on this
// machine (1Password reads, ssh agent signs), so a notification can say
// whether a request is routine or new, and `bankshot activity` and the
// menubar can show what happened after the toasts are gone.
//
// The log lives in memory and, once Open names a file, is also appended to
// it as JSON lines, so history and "seen N×" survive a daemon restart.
// "First time" means first within the last Capacity requests.
package activity

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// Capacity is how many requests the log keeps.
const Capacity = 500

// Entry is one request. IDs only grow, across restarts too when the log is
// persisted, so a reader can tell new entries from ones it has seen.
type Entry struct {
	ID         int           `json:"id"`
	Time       time.Time     `json:"time"`
	Kind       string        `json:"kind"`   // "op" or "agent"
	Caller     string        `json:"caller"` // who asked, as one line
	CallerKey  string        `json:"caller_key,omitempty"`
	Subject    string        `json:"subject"` // what it touched, as one line
	SubjectKey string        `json:"subject_key,omitempty"`
	Outcome    string        `json:"outcome,omitempty"` // "", "ok", "exit 1", "sign requested", "error: ..."
	Duration   time.Duration `json:"duration,omitempty"`

	// Parts of the caller, for views richer than one line.
	Node         string `json:"node,omitempty"`
	Rig          string `json:"rig,omitempty"`
	RigTitle     string `json:"rig_title,omitempty"`
	Reason       string `json:"reason,omitempty"`
	ReasonSource string `json:"reason_source,omitempty"`
}

// Log is a fixed-size, concurrency-safe ring of entries.
type Log struct {
	mu      sync.Mutex
	entries []Entry
	next    int
	now     func() time.Time

	file  *os.File // nil until Open
	lines int      // lines in file, to know when to compact it
}

// New returns an empty log.
func New() *Log { return &Log{now: time.Now} }

// Open loads the entries persisted at path and appends every later change
// there. Each line is a whole entry; a later line for the same ID replaces an
// earlier one, which is how Finish lands. A missing file starts empty, and a
// line that doesn't parse is skipped rather than failing the daemon.
func (l *Log) Open(path string) error {
	l.mu.Lock()
	defer l.mu.Unlock()

	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	if f, err := os.Open(path); err == nil {
		byID := map[int]int{} // ID -> index in l.entries
		sc := bufio.NewScanner(f)
		sc.Buffer(make([]byte, 0, 64*1024), 1024*1024)
		for sc.Scan() {
			l.lines++
			var e Entry
			if json.Unmarshal(sc.Bytes(), &e) != nil || e.ID == 0 {
				continue
			}
			if i, ok := byID[e.ID]; ok {
				l.entries[i] = e
				continue
			}
			byID[e.ID] = len(l.entries)
			l.entries = append(l.entries, e)
			if e.ID > l.next {
				l.next = e.ID
			}
		}
		_ = f.Close()
		if len(l.entries) > Capacity {
			l.entries = l.entries[len(l.entries)-Capacity:]
		}
	} else if !os.IsNotExist(err) {
		return err
	}

	f, err := os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	l.file = f
	if l.lines > 2*Capacity {
		return l.compact()
	}
	return nil
}

// Close stops persisting.
func (l *Log) Close() error {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.file == nil {
		return nil
	}
	err := l.file.Close()
	l.file = nil
	return err
}

// persist appends e to the file. Persistence is best effort: the in-memory
// log stays authoritative for this run. Called with mu held.
func (l *Log) persist(e Entry) {
	if l.file == nil {
		return
	}
	b, err := json.Marshal(e)
	if err != nil {
		return
	}
	if _, err := l.file.Write(append(b, '\n')); err != nil {
		return
	}
	l.lines++
	if l.lines > 2*Capacity {
		_ = l.compact()
	}
}

// compact rewrites the file to hold just the current entries, through a
// temporary file so a crash leaves either the old file or the new one.
// Called with mu held and l.file open.
func (l *Log) compact() error {
	path := l.file.Name()
	tmp, err := os.CreateTemp(filepath.Dir(path), ".activity-*")
	if err != nil {
		return err
	}
	w := bufio.NewWriter(tmp)
	for _, e := range l.entries {
		b, err := json.Marshal(e)
		if err != nil {
			continue
		}
		_, _ = w.Write(append(b, '\n'))
	}
	if err := w.Flush(); err != nil {
		_ = tmp.Close()
		_ = os.Remove(tmp.Name())
		return err
	}
	if err := tmp.Chmod(0o600); err != nil {
		_ = tmp.Close()
		_ = os.Remove(tmp.Name())
		return err
	}
	if err := tmp.Close(); err != nil {
		_ = os.Remove(tmp.Name())
		return err
	}
	if err := os.Rename(tmp.Name(), path); err != nil {
		_ = os.Remove(tmp.Name())
		return err
	}
	f, err := os.OpenFile(path, os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_ = l.file.Close()
	l.file = f
	l.lines = len(l.entries)
	return nil
}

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
	l.persist(e)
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
			l.persist(l.entries[i])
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
	// The log outlives a day now, so name the day when it wasn't today.
	when := last.Local().Format("15:04")
	if y, m, d := last.Local().Date(); !sameDay(y, m, d, l.now().Local()) {
		when = last.Local().Format("Jan 2 15:04")
	}
	return fmt.Sprintf("Seen %d×, last %s", count, when)
}

func sameDay(y int, m time.Month, d int, t time.Time) bool {
	ty, tm, td := t.Date()
	return y == ty && m == tm && d == td
}
