package cli

import (
	"encoding/json"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/phinze/bankshot/pkg/protocol"
	"github.com/spf13/cobra"
)

func newActivityCmd() *cobra.Command {
	var limit int
	var asJSON bool
	cmd := &cobra.Command{
		Use:   "activity",
		Short: "Show recent requests that acted as you on this machine",
		Long: `Lists recent 1Password reads and ssh agent signs the daemon served for remote
callers: when, who asked, what it touched, and how it ended. The daemon keeps
the last 500 on disk, so they survive a restart.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, args []string) error {
			payload, err := json.Marshal(protocol.ActivityRequest{Limit: limit})
			if err != nil {
				return err
			}
			resp, err := sendRequest(&protocol.Request{
				ID:      uuid.New().String(),
				Type:    protocol.CommandActivity,
				Payload: payload,
			})
			if err != nil {
				return err
			}
			if !resp.Success {
				return fmt.Errorf("failed to list activity: %s", resp.Error)
			}
			var act protocol.ActivityResponse
			if err := json.Unmarshal(resp.Data, &act); err != nil {
				return fmt.Errorf("failed to parse activity: %w", err)
			}
			if asJSON {
				if act.Entries == nil {
					act.Entries = []protocol.ActivityEntry{}
				}
				enc := json.NewEncoder(cmd.OutOrStdout())
				enc.SetIndent("", "  ")
				return enc.Encode(act.Entries)
			}
			if len(act.Entries) == 0 {
				fmt.Println("No activity since the daemon started")
				return nil
			}
			for _, e := range act.Entries {
				fmt.Println(formatActivity(e))
			}
			return nil
		},
	}
	cmd.Flags().IntVarP(&limit, "limit", "n", 20, "how many recent requests to show (0 for all)")
	cmd.Flags().BoolVar(&asJSON, "json", false, "print the entries as JSON")
	return cmd
}

// formatActivity renders one entry as a line: time, kind, outcome, subject,
// then who asked.
func formatActivity(e protocol.ActivityEntry) string {
	when := e.Time
	if t, err := time.Parse(time.RFC3339, e.Time); err == nil {
		when = t.Local().Format("Jan 02 15:04:05")
	}
	outcome := e.Outcome
	if outcome == "" {
		outcome = "running"
	}
	if e.DurationMS > 0 {
		outcome += fmt.Sprintf(" %.1fs", float64(e.DurationMS)/1000)
	}
	caller := e.Caller
	if caller == "" {
		caller = "local caller"
	}
	if e.RigTitle != "" {
		caller = e.RigTitle + " · " + caller
	}
	return fmt.Sprintf("%s  %-5s  %-16s  %s\n    %s", when, e.Kind, outcome, e.Subject, caller)
}
