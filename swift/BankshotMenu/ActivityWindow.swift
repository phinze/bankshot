import AppKit
import SwiftUI

/// What the sidebar narrows the log to.
enum Scope: Hashable {
    case all, onePassword, ssh, config, failed
    case requester(String)
}

/// The full log: sidebar of scopes and rigs, a sortable table, and the
/// selected request in detail.
struct ActivityWindow: View {
    @ObservedObject var store: ActivityStore
    @ObservedObject var chrome: WindowChrome
    @State private var scope: Scope? = .all
    @State private var search = ""
    @State private var sortOrder = [KeyPathComparator(\Entry.order, order: .reverse)]

    var body: some View {
        NavigationSplitView(columnVisibility: $chrome.columns) {
            Sidebar(store: store, scope: $scope)
                .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } content: {
            table
                .navigationSplitViewColumnWidth(min: 460, ideal: 620)
        } detail: {
            Group {
                if let id = store.selection, let entry = store.timeline.first(where: { $0.id == id }) {
                    if let landed = entry.landed {
                        LandedDetailView(entry: entry, landed: landed)
                    } else {
                        DetailView(entry: entry)
                    }
                } else {
                    EmptyState(symbol: "sidebar.right", title: "No Selection", message: "Pick a row to see what happened and why.")
                        .frame(maxHeight: .infinity)
                }
            }
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 420)
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search activity")
        .onAppear { chrome.setTitle(title, subtitle) }
        .onChange(of: [title, subtitle]) { chrome.setTitle($0[0], $0[1]) }
        .frame(minWidth: 860, minHeight: 440)
    }

    private var title: String {
        switch scope ?? .all {
        case .all: return "All Activity"
        case .onePassword: return "1Password"
        case .ssh: return "SSH Keys"
        case .config: return "Configuration"
        case .failed: return "Failed"
        case .requester(let r): return r
        }
    }

    private var subtitle: String {
        let n = rows.count
        let noun: String
        switch scope ?? .all {
        case .all: noun = store.sync.landed.isEmpty ? "request" : "event"
        case .config: noun = "update"
        default: noun = "request"
        }
        return n == 1 ? "1 \(noun)" : "\(n) \(noun)s"
    }

    private var rows: [Entry] {
        var list = store.timeline.filter { e in
            switch scope ?? .all {
            case .all: return true
            case .onePassword: return e.kind == "op"
            case .ssh: return e.kind == "agent"
            case .config: return e.landed != nil
            case .failed: return e.state == .failed
            case .requester(let r): return e.requester == r
            }
        }
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            list = list.filter { $0.matches(q) }
        }
        return list.sorted(using: sortOrder)
    }

    private var table: some View {
        Table(rows, selection: $store.selection, sortOrder: $sortOrder) {
            TableColumn("Time", value: \.order) { e in
                Text(Formatting.short(e.date)).monospacedDigit().foregroundColor(.secondary)
                    .help(Formatting.long(e.date))
            }
            .width(min: 48, ideal: 56, max: 80)
            TableColumn("Request", value: \.headline) { e in
                HStack(spacing: 8) {
                    KindTile(kind: e.kind, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(e.headline).lineLimit(1).truncationMode(.middle)
                            // Success is the norm; only say so when it wasn't.
                            if e.state == .failed || e.state == .running {
                                OutcomeLabel(entry: e).font(.caption).lineLimit(1)
                            }
                        }
                        if let why = e.why {
                            Text(why).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 3)
            }
            .width(min: 200, ideal: 300)
            TableColumn("Requester", value: \.requester) { e in
                Text(e.requester).lineLimit(1)
            }
            .width(min: 80, ideal: 130)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        // Rows that arrive while scrolled out of view get this height until
        // they're measured, and the default 24 can stick and cut them off. So
        // it's the height of a full two-line row.
        .environment(\.defaultMinListRowHeight, 44)
        .overlay {
            if rows.isEmpty {
                EmptyState(symbol: search.isEmpty ? "tray" : "magnifyingglass",
                           title: search.isEmpty ? "Nothing Here" : "No Results",
                           message: search.isEmpty ? "No requests in this list yet." : "Nothing matches “\(search)”.")
            }
        }
    }
}

private struct Sidebar: View {
    @ObservedObject var store: ActivityStore
    @Binding var scope: Scope?

    var body: some View {
        List(selection: $scope) {
            Section {
                item("All Activity", "tray.full", .all, count: store.timeline.count)
                item("1Password", "key.fill", .onePassword, count: store.entries.filter { $0.kind == "op" }.count)
                item("SSH Keys", "terminal.fill", .ssh, count: store.entries.filter { $0.kind == "agent" }.count)
                if !store.sync.landed.isEmpty {
                    item("Configuration", "arrow.down.circle.fill", .config, count: store.sync.landed.count)
                }
                let failed = store.entries.filter { $0.state == .failed }.count
                if failed > 0 { item("Failed", "exclamationmark.triangle.fill", .failed, count: failed) }
            }
            Section("Requesters") {
                ForEach(requesters, id: \.name) { r in
                    item(r.name, r.isRig ? "shippingbox" : "desktopcomputer", .requester(r.name), count: r.count)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private struct Requester { let name: String; var count: Int; let isRig: Bool }

    /// Who has asked, most recently active first (entries are newest first).
    private var requesters: [Requester] {
        var out: [Requester] = []
        var index: [String: Int] = [:]
        for e in store.entries {
            if let i = index[e.requester] {
                out[i].count += 1
            } else {
                index[e.requester] = out.count
                out.append(Requester(name: e.requester, count: 1, isRig: !(e.rig ?? "").isEmpty))
            }
        }
        return out
    }

    private func item(_ title: String, _ symbol: String, _ s: Scope, count: Int) -> some View {
        Label {
            HStack {
                Text(title).lineLimit(1)
                Spacer()
                Text("\(count)").foregroundColor(.secondary).monospacedDigit().font(.callout)
            }
        } icon: {
            Image(systemName: symbol)
        }
        .tag(s)
    }
}

/// Everything known about one request, laid out like an item in 1Password.
private struct DetailView: View {
    let entry: Entry

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 12) {
                    KindTile(kind: entry.kind, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.headline).font(.title3.weight(.semibold)).textSelection(.enabled)
                        Text("\(entry.kindLabel) · \(entry.requester)").foregroundColor(.secondary)
                    }
                }

                if let why = entry.why {
                    Text(why)
                        .font(.body)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
                        .textSelection(.enabled)
                }

                FieldGroup {
                    Field("Outcome") { OutcomeLabel(entry: entry) }
                    if let d = entry.durationLabel { Field("Took") { Text(d) } }
                    Field("When") { Text(Formatting.long(entry.date)) }
                }

                FieldGroup {
                    let parts = entry.detailParts
                    if parts.isEmpty {
                        Field("Request") { Text(entry.subject) }
                    } else {
                        ForEach(parts, id: \.0) { key, value in
                            Field(key) { Text(value).font(.system(.body, design: .monospaced)) }
                        }
                    }
                }

                FieldGroup {
                    if let t = entry.rigTitle, !t.isEmpty { Field("Rig") { Text(t) } }
                    if let r = entry.rig, !r.isEmpty { Field("Rig ID") { Text(r).font(.system(.body, design: .monospaced)) } }
                    if let n = entry.node, !n.isEmpty { Field("Host") { Text(n) } }
                    Field("Caller") { Text(entry.caller.isEmpty ? "Local caller" : entry.caller) }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One configuration update that landed: when, and everything it brought in.
private struct LandedDetailView: View {
    let entry: Entry
    let landed: ConfigSync.Landed

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 12) {
                    KindTile(kind: entry.kind, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Configuration update").font(.title3.weight(.semibold))
                        Text("Landed \(Formatting.ago(entry.date))").foregroundColor(.secondary)
                    }
                }

                FieldGroup {
                    Field("When") { Text(Formatting.long(entry.date)) }
                    Field("Revision") { Text(landed.revision).font(.system(.body, design: .monospaced)) }
                }

                if !landed.commits.isEmpty {
                    FieldGroup {
                        ForEach(Array(landed.commits.enumerated()), id: \.offset) { _, c in
                            Field(c.0) { Text(c.1) }
                        }
                    }
                }

                if let updates = landed.updates, !updates.isEmpty {
                    FieldGroup {
                        Field("Routine updates") { Text(updates.joined(separator: ", ")) }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct FieldGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

private struct Field<Value: View>: View {
    let label: String
    @ViewBuilder let value: () -> Value
    init(_ label: String, @ViewBuilder value: @escaping () -> Value) {
        self.label = label
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundColor(.secondary)
            value().textSelection(.enabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 12) }
    }
}

/// What the activity view and its AppKit window share: a hosted view's own
/// title and sidebar button don't reach the window.
final class WindowChrome: ObservableObject {
    @Published var columns = NavigationSplitViewVisibility.all
    /// The view can appear, and set its title, before its window is attached.
    weak var window: NSWindow? { didSet { applyTitle() } }
    private var title = "All Activity"
    private var subtitle = ""

    func setTitle(_ title: String, _ subtitle: String) {
        self.title = title
        self.subtitle = subtitle
        applyTitle()
    }

    private func applyTitle() {
        window?.title = title
        window?.subtitle = subtitle
    }
}

/// Owns the activity window, and makes Bankshot a regular app while it's open:
/// in the Dock and Cmd-Tab, with its own menus.
///
/// This is an AppKit window rather than a SwiftUI Window scene. Opened from a
/// menu bar app, that scene laid its content out under the title bar, and only
/// its first opening could be told apart to make the app a regular one.
final class ActivityWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    static let shared = ActivityWindowController()
    private let chrome = WindowChrome()
    private var window: NSWindow?

    func show(_ store: ActivityStore) {
        let window = self.window ?? makeWindow(store)
        self.window = window
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let out = flagValue("--snapshot-window") {
            if let id = flagValue("--select").flatMap(Int.init) { store.selection = id }
            snapshot(window, to: out)
        }
    }

    var isOpen: Bool { window.map { $0.isVisible || $0.isMiniaturized } ?? false }

    func close() { window?.close() }

    private func makeWindow(_ store: ActivityStore) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(
            rootView: ActivityWindow(store: store, chrome: chrome)))
        chrome.window = window
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        let toolbar = NSToolbar(identifier: "BankshotActivity")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 1100, height: 640))
        window.center()
        window.setFrameAutosaveName("BankshotActivity")
        return window
    }

    private static let sidebarItem = NSToolbarItem.Identifier("sidebar")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.sidebarItem] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.sidebarItem] }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard id == Self.sidebarItem else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = "Sidebar"
        item.toolTip = "Show or hide the sidebar"
        item.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Toggle Sidebar")
        item.isBordered = true
        item.isNavigational = true
        item.target = self
        item.action = #selector(toggleSidebar)
        return item
    }

    @objc func toggleSidebar() {
        withAnimation { chrome.columns = chrome.columns == .all ? .doubleColumn : .all }
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

/// Draws the window's content to out.png and out-dark.png, then quits:
/// a way to look at the window without screen recording permission.
private func snapshot(_ window: NSWindow, to path: String) {
    let shots: [(String, NSAppearance.Name)] = [("", .aqua), ("-dark", .darkAqua)]
    func take(_ i: Int) {
        guard i < shots.count else { exit(0) }
        window.appearance = NSAppearance(named: shots[i].1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
            view.cacheDisplay(in: view.bounds, to: rep)
            let out = shots[i].0.isEmpty ? path : path.replacingOccurrences(of: ".png", with: shots[i].0 + ".png")
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            take(i + 1)
        }
    }
    take(0)
}
