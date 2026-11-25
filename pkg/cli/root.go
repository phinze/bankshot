package cli

import (
	"github.com/phinze/bankshot/version"
	"github.com/spf13/cobra"
)

var (
	socketPath string
	verbose    bool
)

func NewRootCmd() *cobra.Command {
	rootCmd := &cobra.Command{
		Use:   "bankshot",
		Short: "Bankshot client - opens URLs and manages port forwards",
		Long: `Bankshot client communicates with the bankshot daemon to:
- Open URLs in your local browser from remote sessions
- Forward ports on request (bankshot forward, bankshot wrap)
- Check daemon status`,
		Version:      version.GetFullVersion(),
		SilenceUsage: true,
	}

	rootCmd.PersistentFlags().StringVarP(&socketPath, "socket", "s", "", "Path to bankshot socket")
	rootCmd.PersistentFlags().BoolVarP(&verbose, "verbose", "v", false, "Verbose output")

	rootCmd.AddCommand(newOpenCmd())
	rootCmd.AddCommand(newForwardCmd())
	rootCmd.AddCommand(newUnforwardCmd())
	rootCmd.AddCommand(newStatusCmd())
	rootCmd.AddCommand(newListCmd())
	rootCmd.AddCommand(newConfigCmd())
	rootCmd.AddCommand(newWrapCmd())
	rootCmd.AddCommand(newMonitorCmd())
	rootCmd.AddCommand(newOpProxyCmd())
	rootCmd.AddCommand(newActivityCmd())
	rootCmd.AddCommand(newPasteCmd())
	rootCmd.AddCommand(newWlPasteCmd())

	return rootCmd
}
