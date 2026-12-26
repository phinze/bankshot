import AppKit
import SwiftUI

/// The menu bar icon: a key, filled while a request is in flight (an op read
/// waiting on 1Password), dimmed when bankshotd isn't answering. The log
/// never counts; only what needs Paul does (an update waiting for Install).
struct MenuBarLabel: View {
    @ObservedObject var store: ActivityStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        icon.onAppear {
            // The label is the one view on screen at launch, so it's where
            // `--open-window` can reach openWindow.
            guard AppState.shared.openAtLaunch else { return }
            AppState.shared.openAtLaunch = false
            AppState.shared.windowRequested = true
            openWindow(id: "activity")
        }
    }

    @ViewBuilder private var icon: some View {
        if store.needsYou > 0 {
            HStack(spacing: 3) {
                Image(systemName: "key.horizontal.fill")
                Text("\(store.needsYou)").monospacedDigit()
            }
        } else if store.problem != nil {
            Image(systemName: "key.horizontal")
                .symbolRenderingMode(.hierarchical)
                .opacity(0.5)
        } else if !store.running.isEmpty {
            Image(systemName: "key.horizontal.fill")
        } else {
            Image(systemName: "key.horizontal")
        }
    }
}

/// The panel that drops from the menu bar: the latest requests and landed
/// updates, newest first by day, and a way into the full log.
struct PanelView: View {
    @ObservedObject var store: ActivityStore
    /// Lays out without AppKit-backed views, which ImageRenderer can't draw.
    var staticRender = false
    @Environment(\.openWindow) private var openWindow

    private let maxRows = 30

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            InboxSection(store: store)
            content
            Divider()
            footer
        }
        .frame(width: 372)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Bankshot").font(.system(size: 13, weight: .semibold))
                Text(summary).font(.system(size: 11)).foregroundColor(.secondary)
            }
            Spacer()
            if staticRender {
                Image(systemName: "ellipsis.circle").font(.system(size: 14)).foregroundColor(.secondary)
            } else {
            Menu {
                Button("Open Activity Window") { showWindow(nil) }
                if store.configSync != nil {
                    Button("Check for Configuration Updates") { store.checkForUpdates() }
                }
                Divider()
                Button("Quit Bankshot Menu") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 11)
        .padding(.bottom, 9)
    }

    private var summary: String {
        if store.sync.offer != nil { return "An update is ready to install" }
        if let problem = store.problem { return problem }
        let running = store.running.count
        if running > 0 { return running == 1 ? "1 request waiting" : "\(running) requests waiting" }
        let today = store.entries.filter { Calendar.current.isDateInToday($0.date) }.count
        switch today {
        case 0: return "Nothing today"
        case 1: return "1 request today"
        default: return "\(today) requests today"
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if let problem = store.problem, store.entries.isEmpty {
            EmptyState(symbol: "bolt.horizontal.circle", title: "Can't reach bankshotd", message: problem)
        } else if !store.loaded {
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else if store.timeline.isEmpty {
            EmptyState(symbol: "checkmark.shield", title: "No requests yet",
                       message: "1Password reads and SSH key signs from your other machines show up here.")
        } else {
            if staticRender {
                rows(now: Date())
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    ScrollView { rows(now: context.date) }
                        .frame(height: listHeight)
                }
            }
        }
    }

    private func rows(now: Date) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(sections(now: now), id: \.title) { section in
                SectionHeading(title: section.title)
                ForEach(section.entries) { entry in
                    Button { showWindow(entry.id) } label: {
                        PanelRow(entry: entry, now: now)
                    }
                    .buttonStyle(HoverRowStyle())
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }

    private var listHeight: CGFloat {
        // Grow with the list up to a comfortable panel, then scroll.
        let rows = min(store.timeline.count, maxRows)
        return min(CGFloat(rows) * 58 + 40, 440)
    }

    private struct Section { let title: String; let entries: [Entry] }

    private func sections(now: Date) -> [Section] {
        let shown = Array(store.timeline.prefix(maxRows))
        var out: [Section] = []
        var current: (String, [Entry])?
        for e in shown {
            let h = Formatting.dayHeading(e.date, now: now)
            if current?.0 == h {
                current?.1.append(e)
            } else {
                if let c = current { out.append(Section(title: c.0, entries: c.1)) }
                current = (h, [e])
            }
        }
        if let c = current { out.append(Section(title: c.0, entries: c.1)) }
        return out
    }

    // MARK: Footer

    private var footer: some View {
        Button { showWindow(nil) } label: {
            HStack {
                Text("Show All Activity")
                Spacer()
                if store.timeline.count > maxRows {
                    Text("\(store.timeline.count)").foregroundColor(.secondary).monospacedDigit()
                }
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .buttonStyle(HoverRowStyle())
        .padding(6)
    }

    private func showWindow(_ selection: Entry.ID?) {
        if let selection { store.selection = selection }
        AppState.shared.windowRequested = true
        openWindow(id: "activity")
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct SectionHeading: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PanelRow: View {
    let entry: Entry
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            KindTile(kind: entry.kind, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(entry.headline)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(entry.landed == nil ? .middle : .tail)
                    Spacer(minLength: 4)
                    Text(Formatting.clock(entry.date, now: now))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }
                if let landed = entry.landed {
                    LandedDetail(landed: landed)
                } else {
                    Text(byline)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                if entry.landed == nil, let why = entry.why {
                    Text(why)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if entry.state == .running || entry.state == .failed {
                    OutcomeLabel(entry: entry).font(.system(size: 11)).padding(.top, 1)
                }
            }
        }
        .padding(.vertical, 7)
        .padding(.leading, 8)
        .padding(.trailing, 8)
    }

    private var byline: String {
        var parts = [entry.requester]
        if let d = entry.where_ { parts.append(d) }
        return parts.joined(separator: " · ")
    }
}

/// Under an install's first change: the others someone wrote, then what
/// routine bumps moved, in one line.
private struct LandedDetail: View {
    let landed: ConfigSync.Landed

    private let maxCommits = 3

    var body: some View {
        ForEach(Array(landed.commits.prefix(maxCommits).dropFirst().enumerated()), id: \.offset) { _, c in
            Text(c.1).font(.system(size: 13, weight: .medium)).lineLimit(1)
        }
        if landed.commits.count > maxCommits {
            Text("and \(landed.commits.count - maxCommits) more")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
        Text(landed.summary)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .lineLimit(1)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .light))
                .foregroundColor(.secondary)
                .padding(.bottom, 4)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
    }
}
