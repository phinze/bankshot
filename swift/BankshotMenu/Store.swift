import AppKit
import Combine
import Foundation

/// Polls bankshotd's activity log.
///
/// The log is something to look back at, not an inbox: a request Paul saw
/// as a toast doesn't need clearing again here, so nothing tracks "unread".
/// The only live state is a request still in flight (an op read waiting on
/// 1Password). Things that need Paul to act get their own place later.
final class ActivityStore: ObservableObject {
    @Published private(set) var entries: [Entry] = []  // newest first
    @Published private(set) var problem: String?
    @Published private(set) var loaded = false
    @Published var selection: Entry.ID?

    let client: DaemonClient
    private let queue = DispatchQueue(label: "bankshot.menu.poll", qos: .utility)
    private var timer: Timer?

    init(client: DaemonClient) {
        self.client = client
    }

    var running: [Entry] { entries.filter { $0.state == .running } }

    func start() {
        refresh()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        let client = self.client
        queue.async { [weak self] in
            let result = Result { try client.activity() }
            DispatchQueue.main.async { self?.apply(result) }
        }
    }

    /// One fetch on the calling thread, for offscreen rendering.
    func loadSynchronously() {
        apply(Result { try client.activity() })
    }

    private func apply(_ result: Result<[Entry], Error>) {
        switch result {
        case .success(let list):
            let newestFirst = Array(list.reversed())
            if newestFirst != entries { entries = newestFirst }
            if problem != nil { problem = nil }
        case .failure(let err):
            let msg = err.localizedDescription
            if problem != msg { problem = msg }
        }
        loaded = true
    }
}
