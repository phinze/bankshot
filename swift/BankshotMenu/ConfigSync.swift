import Foundation

/// A configuration sync that builds updates in the background and waits for
/// the user to install them (nix-config-sync on Paul's Mac). The menubar only
/// reads its files and runs its command; the sync owns the offer, the lock,
/// the power checks and the Touch ID prompt.
///
/// Files, in `stateDir`:
///   status.json   {phase, message, time}: the last thing the sync did
///   pending.json  {revision, built_at, changes: ["abc1234 subject", ...]}:
///                 present only while an update waits for Install
///   history.jsonl {revision, installed_at, changes: [...], updates: ["input", ...]}
///                 per line, oldest first: what each install brought in.
///                 `updates` names what automated bumps moved. Optional.
struct ConfigSync {
    let stateDir: String
    let command: String

    /// From `--sync-state DIR --sync-command PATH`; nil unless both are set.
    static func fromArguments() -> ConfigSync? {
        guard let dir = flagValue("--sync-state"), let cmd = flagValue("--sync-command") else { return nil }
        return ConfigSync(stateDir: (dir as NSString).expandingTildeInPath,
                          command: (cmd as NSString).expandingTildeInPath)
    }

    struct Status: Decodable, Equatable {
        let phase: String
        let message: String
        let time: String
        var date: Date { ISO8601DateFormatter().date(from: time) ?? .distantPast }
    }

    struct Offer: Decodable, Equatable {
        let revision: String
        let builtAt: String?
        let changes: [String]?

        enum CodingKeys: String, CodingKey {
            case revision, changes
            case builtAt = "built_at"
        }

        var shortRevision: String { String(revision.prefix(8)) }
        var builtDate: Date? { builtAt.flatMap { ISO8601DateFormatter().date(from: $0) } }
        var commits: [(String, String)] { splitCommits(changes) }
    }

    /// One finished install.
    struct Landed: Decodable, Hashable {
        let revision: String
        let installedAt: String
        let changes: [String]?
        let updates: [String]?

        enum CodingKeys: String, CodingKey {
            case revision, changes, updates
            case installedAt = "installed_at"
        }

        var shortRevision: String { String(revision.prefix(8)) }
        var date: Date { ISO8601DateFormatter().date(from: installedAt) ?? .distantPast }
        var commits: [(String, String)] { splitCommits(changes) }
    }

    /// "abc1234 subject" lines as ("abc1234", "subject") pairs.
    private static func splitCommits(_ lines: [String]?) -> [(String, String)] {
        (lines ?? []).map { line in
            guard let space = line.firstIndex(of: " ") else { return (line, "") }
            return (String(line[..<space]), String(line[line.index(after: space)...]))
        }
    }

    struct State: Equatable {
        var status: Status?
        var offer: Offer?
        var landed: [Landed] = []  // newest first
    }

    func read() -> State {
        func load<T: Decodable>(_ name: String) -> T? {
            let url = URL(fileURLWithPath: stateDir).appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        return State(status: load("status.json"), offer: load("pending.json"), landed: readLanded())
    }

    /// The install history. A sync that writes none has none, and a line that
    /// doesn't parse is skipped rather than hiding the rest.
    private func readLanded() -> [Landed] {
        let url = URL(fileURLWithPath: stateDir).appendingPathComponent("history.jsonl")
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        return data.split(separator: UInt8(ascii: "\n"))
            .compactMap { try? decoder.decode(Landed.self, from: Data($0)) }
            .reversed()
    }

    /// Runs `command args...` and reports its exit code and what it printed.
    func run(_ args: [String], completion: @escaping (Int32, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: command)
            p.arguments = args
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            do {
                try p.run()
            } catch {
                DispatchQueue.main.async { completion(-1, error.localizedDescription) }
                return
            }
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            p.waitUntilExit()
            let status = p.terminationStatus
            DispatchQueue.main.async {
                completion(status, out.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }
}
