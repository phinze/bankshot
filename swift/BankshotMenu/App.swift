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

@main
struct BankshotMenuApp: App {
    private let store: ActivityStore

    init() {
        store = ActivityStore(client: DaemonClient(socketPath: socketPath()),
                              configSync: ConfigSync.fromArguments())
        // `--render-panel out.png` draws the menu bar panel offscreen and
        // exits: a way to look at it without clicking the menu bar.
        if let out = flagValue("--render-panel") {
            renderPanel(store: store, to: out)
            exit(0)
        }
        store.start()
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
