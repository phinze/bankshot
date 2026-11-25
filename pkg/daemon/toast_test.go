package daemon

import (
	"testing"

	"github.com/phinze/bankshot/pkg/opproxy"
	"github.com/phinze/bankshot/pkg/protocol"
)

func TestOpToast(t *testing.T) {
	o := &protocol.Origin{
		Node: "foxtrotbase", Rig: "mac-sync-app", RigTitle: "mac sync app",
		Chain: []string{"claude", "bash", "op"}, Reason: "Read the GitHub token for the release", ReasonSource: "claude",
	}
	got := opToast(o, opproxy.Describe([]string{"read", "op://cli/github-token/credential"}), "First time")
	want := toast{
		Title:    "mac sync app wants github-token",
		Subtitle: "credential, from the cli vault",
		Body:     "Latest step: Read the GitHub token for the release\nFirst time · claude › bash › op on foxtrotbase",
		Thread:   "rig-mac-sync-app",
	}
	if got != want {
		t.Errorf("opToast =\n%+v\nwant\n%+v", got, want)
	}
}

func TestAgentToast(t *testing.T) {
	o := &protocol.Origin{
		Node: "foxtrotbase", Rig: "hopwatch", Chain: []string{"claude", "fish", "jj", "git", "ssh"},
		Action: "git push to github.com (phinze/rig)", Reason: "ship it", ReasonSource: "env",
	}
	got := agentToast(o, "Seen 2×, last 08:14")
	if got.Title != "rig hopwatch wants SSH key" ||
		got.Subtitle != "git push to github.com (phinze/rig)" ||
		got.Body != "“ship it”\nSeen 2×, last 08:14 · jj › git › ssh on foxtrotbase" {
		t.Errorf("agentToast = %+v", got)
	}
	if bare := agentToast(&protocol.Origin{Node: "foxtrotbase"}, "First time"); bare.Title != "foxtrotbase wants SSH key" || bare.Subtitle != "ssh agent request" || bare.Body != "First time" {
		t.Errorf("bare agentToast = %+v", bare)
	}
}
