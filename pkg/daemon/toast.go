package daemon

import (
	"strings"

	"github.com/phinze/bankshot/pkg/opproxy"
	"github.com/phinze/bankshot/pkg/protocol"
)

// toast is a notification laid out for a person: the title says who wants
// what, the subtitle says exactly what, and the body says why and whether
// it's routine.
type toast struct {
	Title, Subtitle, Body, Thread string
}

// requester names who's asking, as the start of a sentence: the rig's title
// when there is one, since that's the task a person recognizes.
func requester(o *protocol.Origin) string {
	switch {
	case o == nil:
		return "This Mac"
	case o.RigTitle != "":
		return o.RigTitle
	case o.Rig != "":
		return "rig " + o.Rig
	case o.Node != "":
		return o.Node
	}
	return "Someone"
}

func opToast(o *protocol.Origin, s opproxy.Subject, novelty string) toast {
	t := toast{Thread: thread(o)}
	if s.Item != "" {
		t.Title = requester(o) + " wants " + s.Item
	} else {
		t.Title = requester(o) + " wants op " + s.Action
	}
	switch {
	case s.Field != "" && s.Vault != "":
		t.Subtitle = s.Field + ", from the " + s.Vault + " vault"
	case s.Vault != "" && s.Item != "":
		t.Subtitle = "from the " + s.Vault + " vault"
	case s.Vault != "":
		t.Subtitle = s.Action + " in the " + s.Vault + " vault"
	}
	t.Body = body(o, novelty)
	return t
}

func agentToast(o *protocol.Origin, novelty string) toast {
	t := toast{
		Title:    requester(o) + " wants SSH key",
		Subtitle: "ssh agent request",
		Thread:   thread(o),
	}
	if o != nil && o.Action != "" {
		t.Subtitle = o.Action
	}
	t.Body = body(o, novelty)
	return t
}

// body is the why (when the caller gave one) over the how-routine and where.
func body(o *protocol.Origin, novelty string) string {
	var lines []string
	if o != nil && o.Reason != "" {
		if o.ReasonSource == "claude" {
			lines = append(lines, "Latest step: "+o.Reason)
		} else {
			lines = append(lines, "“"+o.Reason+"”")
		}
	}
	where := novelty
	if o != nil && len(o.Chain) > 0 {
		// The last few processes are the ones that say what's happening;
		// the shells and agent above them are the same every time.
		tail := o.Chain[max(0, len(o.Chain)-chainShown):]
		chain := strings.Join(tail, " › ")
		if o.Node != "" {
			chain += " on " + o.Node
		}
		if where != "" {
			where += " · "
		}
		where += chain
	}
	if where != "" {
		lines = append(lines, where)
	}
	return strings.Join(lines, "\n")
}

// chainShown is how much of the caller's process chain a toast shows.
const chainShown = 3

// thread groups a rig's notifications together in Notification Center.
func thread(o *protocol.Origin) string {
	if o == nil {
		return "bankshot"
	}
	if o.Rig != "" {
		return "rig-" + o.Rig
	}
	return "node-" + o.Node
}
