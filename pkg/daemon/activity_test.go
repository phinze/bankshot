package daemon

import (
	"encoding/json"
	"os/exec"
	"testing"

	"github.com/phinze/bankshot/pkg/protocol"
)

func TestOpProxyRecordsActivity(t *testing.T) {
	d := newTailnetDaemon(t)
	d.config.OpProxy.Enabled = true
	echo, err := exec.LookPath("echo")
	if err != nil {
		t.Skip("no echo on PATH")
	}
	d.config.OpProxy.OpPath = echo

	op := request(t, protocol.CommandOpProxy, protocol.OpProxyRequest{Args: []string{"read", "op://cli/github-token/credential"}})
	op.Origin = &protocol.Origin{Node: "foxtrotbase", Rig: "hopwatch", Chain: []string{"claude", "op"},
		RigTitle: "hop watch", Reason: "Push the branch", ReasonSource: "claude"}
	if resp := d.handleCommand(op, nil); !resp.Success {
		t.Fatalf("op-proxy failed: %s", resp.Error)
	}

	resp := d.handleCommand(request(t, protocol.CommandActivity, protocol.ActivityRequest{}), nil)
	if !resp.Success {
		t.Fatalf("activity failed: %s", resp.Error)
	}
	var act protocol.ActivityResponse
	if err := json.Unmarshal(resp.Data, &act); err != nil {
		t.Fatal(err)
	}
	if len(act.Entries) != 1 {
		t.Fatalf("got %d entries, want 1", len(act.Entries))
	}
	e := act.Entries[0]
	if e.Kind != "op" || e.Outcome != "ok" ||
		e.Subject != "read github-token (vault cli · item github-token · field credential)" ||
		e.Caller != "foxtrotbase · rig hopwatch · claude › op" {
		t.Errorf("unexpected entry: %+v", e)
	}
	if e.ID != 1 || e.Node != "foxtrotbase" || e.Rig != "hopwatch" || e.RigTitle != "hop watch" ||
		e.Reason != "Push the branch" || e.ReasonSource != "claude" {
		t.Errorf("caller parts missing: %+v", e)
	}
	if got := d.activity.Novelty("op", "rig hopwatch", "cli/github-token/credential"); got[:6] != "Seen 1" {
		t.Errorf("second read should be familiar, got %q", got)
	}
}

func TestActivityIsLocalOnly(t *testing.T) {
	d := newTailnetDaemon(t)
	p := &peer{node: "foxtrotbase", ip: "100.99.110.72"}
	if resp := d.handleCommand(request(t, protocol.CommandActivity, protocol.ActivityRequest{}), p); resp.Success {
		t.Error("a tailnet peer read the activity log")
	}
}
