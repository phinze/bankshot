import AppKit
import Combine
import Foundation

/// Polls bankshotd's activity log.
///
/// The log is something to look back at, not an inbox: a request Paul saw
/// as a toast doesn't need clearing again here, so nothing tracks "unread".
/// The only live state is a request still in flight (an op read waiting on
/// 1Password). What does need Paul, a configuration update waiting for
/// Install, comes from the sync's own files and is the only thing that badges.
final class ActivityStore: ObservableObject {
    @Published private(set) var entries: [Entry] = []  // newest first
    /// Requests and landed updates together, newest first.
    @Published private(set) var timeline: [Entry] = []
    @Published private(set) var problem: String?
    @Published private(set) var loaded = false
    @Published var selection: Entry.ID?

    @Published private(set) var sync = ConfigSync.State()
    /// Set from an Install click until the sync's phase moves past it.
    @Published private(set) var installRequested = false
    /// What the sync said when a command it ran didn't go through.
    @Published private(set) var syncError: String?

    let client: DaemonClient
    let configSync: ConfigSync?
    private let queue = DispatchQueue(label: "bankshot.menu.poll", qos: .utility)
    private var timer: Timer?

    init(client: DaemonClient, configSync: ConfigSync? = nil) {
        self.client = client
        self.configSync = configSync
    }

    var running: [Entry] { entries.filter { $0.state == .running } }

    /// How many things are waiting on Paul: the badge on the key.
    var needsYou: Int { sync.offer == nil ? 0 : 1 }

    /// The sync is mid-install: Touch ID is up, or activation is running.
    var installing: Bool {
        guard sync.offer != nil else { return false }
        if installRequested { return true }
        return ["awaiting-auth", "activating"].contains(sync.status?.phase ?? "")
    }

    func install() {
        guard let cs = configSync, !installing else { return }
        installRequested = true
        syncError = nil
        cs.run(["install"]) { [weak self] code, out in
            guard let self else { return }
            if code != 0 {
                self.installRequested = false
                self.syncError = out.isEmpty ? "Install didn't start" : out
            }
            self.refresh()
        }
    }

    /// Asks the sync to look for an update now.
    func checkForUpdates() {
        guard let cs = configSync else { return }
        syncError = nil
        cs.run(["kick"]) { [weak self] code, out in
            if code != 0 { self?.syncError = out.isEmpty ? "Couldn't reach the sync" : out }
            self?.refresh()
        }
    }

    func start() {
        refresh()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        let client = self.client
        let cs = self.configSync
        queue.async { [weak self] in
            let result = Result { try client.activity() }
            let syncState = cs?.read()
            DispatchQueue.main.async {
                self?.apply(result)
                if let syncState { self?.applySync(syncState) }
            }
        }
    }

    /// One fetch on the calling thread, for offscreen rendering.
    func loadSynchronously() {
        apply(Result { try client.activity() })
        if let s = configSync?.read() { applySync(s) }
    }

    private func applySync(_ s: ConfigSync.State) {
        if s != sync {
            // A click is answered once the sync moves: Touch ID up, the offer
            // gone, or a deferral written after the click.
            if installRequested, s.status != sync.status || s.offer == nil {
                installRequested = false
            }
            let moved = s.landed != sync.landed
            sync = s
            if moved { rebuildTimeline() }
        }
    }

    private func rebuildTimeline() {
        timeline = Entry.timeline(requests: entries, landed: sync.landed)
    }

    private func apply(_ result: Result<[Entry], Error>) {
        switch result {
        case .success(let list):
            let newestFirst = Array(list.reversed())
            if newestFirst != entries {
                entries = newestFirst
                rebuildTimeline()
            }
            if problem != nil { problem = nil }
        case .failure(let err):
            let msg = err.localizedDescription
            if problem != msg { problem = msg }
        }
        loaded = true
    }
}
