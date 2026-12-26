import AppKit
import SwiftUI

/// Where bankshotd listens: `--socket PATH`, else $BANKSHOT_SOCKET, else
/// the daemon's default, ~/.bankshot.sock.
func socketPath() -> String {
    if let p = flagValue("--socket") {
        return (p as NSString).expandingTildeInPath
    }
    if let env = ProcessInfo.processInfo.environment["BANKSHOT_SOCKET"], !env.isEmpty {
        return (env as NSString).expandingTildeInPath
    }
    return ("~/.bankshot.sock" as NSString).expandingTildeInPath
}

func flagValue(_ name: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

/// Opened from Finder or Spotlight, the app gets none of the settings its
/// launchd agent passes. If Home Manager set up that agent, start it instead:
/// it's configured, and launchd brings it back after a crash.
func handOffToAgent() -> Bool {
    guard CommandLine.arguments.count == 1 else { return false }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    p.arguments = ["kickstart", "gui/\(getuid())/org.nix-community.home.bankshot-menu"]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

/// Keeps the key in the menu bar when the window's app is quit.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the panel's Quit, the one that means the whole app.
    static var quitting = false
    var store: ActivityStore?

    /// Cmd-Q, or Quit from the Dock, with the window open is about the window:
    /// close it and stay in the menu bar. Logging out still quits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let window = ActivityWindowController.shared
        if AppDelegate.quitting || !window.isOpen || isLoggingOut { return .terminateNow }
        window.close()
        return .terminateCancel
    }

    /// The system's quit event carries a reason only on log out, restart and
    /// shut down.
    private var isLoggingOut: Bool {
        let why = AEKeyword(0x7768_793F)  // 'why?', kAEQuitReason
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.attributeDescriptor(forKeyword: why) != nil || event.paramDescriptor(forKeyword: why) != nil
    }

    /// Opening the app again while it's running shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let store { ActivityWindowController.shared.show(store) }
        return false
    }
}

@main
struct BankshotMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let store: ActivityStore

    init() {
        if handOffToAgent() { exit(0) }
        store = ActivityStore(client: DaemonClient(socketPath: socketPath()),
                              configSync: ConfigSync.fromArguments())
        // `--render-panel out.png` draws the menu bar panel offscreen and
        // exits: a way to look at it without clicking the menu bar.
        if let out = flagValue("--render-panel") {
            renderPanel(store: store, to: out)
            exit(0)
        }
        store.start()
        delegate.store = store
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w")
            }
            CommandGroup(replacing: .appTermination) {
                Button("Close to Menu Bar") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
    }
}

/// Fetches once, then renders the panel to a PNG in both appearances
/// (out.png and out-dark.png).
@MainActor
func renderPanel(store: ActivityStore, to path: String) {
    store.loadSynchronously()
    for (suffix, scheme) in [("", ColorScheme.light), ("-dark", ColorScheme.dark)] {
        let view = PanelView(store: store, staticRender: true)
            .environment(\.colorScheme, scheme)
            .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.97))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { continue }
        let out = suffix.isEmpty ? path : path.replacingOccurrences(of: ".png", with: suffix + ".png")
        try? png.write(to: URL(fileURLWithPath: out))
    }
}
