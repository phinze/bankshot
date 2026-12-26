import Foundation

/// One request bankshotd served as the user, as `bankshot activity --json`
/// and the daemon's activity command report it. A configuration update that
/// landed is an entry too, so both read as one timeline.
struct Entry: Codable, Identifiable, Equatable, Hashable {
    let id: Int
    let time: String
    let kind: String
    let caller: String
    let subject: String
    var outcome: String?
    var durationMS: Int?
    var node: String?
    var rig: String?
    var rigTitle: String?
    var reason: String?
    var reasonSource: String?
    /// Set when this is an install rather than a request.
    var landed: ConfigSync.Landed? = nil
    /// Place in the merged timeline, oldest first.
    var order = 0

    enum CodingKeys: String, CodingKey {
        case id, time, kind, caller, subject, outcome, node, rig, reason
        case durationMS = "duration_ms"
        case rigTitle = "rig_title"
        case reasonSource = "reason_source"
    }

    private static let iso = ISO8601DateFormatter()

    /// Requests and installs in one list, newest first. Each comes in newest first.
    static func timeline(requests: [Entry], landed: [ConfigSync.Landed]) -> [Entry] {
        let installs = landed.map(Entry.init(landed:))
        var out = (requests + installs).map { ($0.date, $0) }.sorted { $0.0 > $1.0 }.map(\.1)
        for i in out.indices { out[i].order = out.count - i }
        return out
    }

    var date: Date { Entry.iso.date(from: time) ?? .distantPast }

    /// Who asked, in the fewest words that still say it: the rig's title,
    /// else its id, else the host.
    var requester: String {
        if landed != nil { return "Configuration" }
        if let t = rigTitle, !t.isEmpty { return t }
        if let r = rig, !r.isEmpty { return "rig \(r)" }
        if let n = node, !n.isEmpty { return n }
        return caller.isEmpty ? "Local caller" : caller
    }

    /// The subject without its parenthesized detail: "read github-token".
    var headline: String {
        if landed != nil { return subject }
        if let r = subject.range(of: " (") { return String(subject[..<r.lowerBound]) }
        return subject.isEmpty ? kindLabel : subject
    }

    /// The parenthesized detail: "vault cli · item github-token · field credential".
    var detail: String? {
        guard let r = subject.range(of: " ("), subject.hasSuffix(")") else { return nil }
        return String(subject[r.upperBound..<subject.index(before: subject.endIndex)])
    }

    /// The detail as labeled parts: [("Vault", "cli"), ("Item", "github-token")].
    var detailParts: [(String, String)] {
        guard let d = detail else { return [] }
        return d.components(separatedBy: " · ").compactMap { part in
            guard let space = part.firstIndex(of: " ") else { return nil }
            let key = part[..<space].capitalized
            return (key, String(part[part.index(after: space)...]))
        }
    }

    /// Where the thing lives, without repeating the headline's item:
    /// "credential · cli vault".
    var where_: String? {
        guard let d = detail else { return nil }
        var vault: String?, field: String?
        for part in d.components(separatedBy: " · ") {
            if part.hasPrefix("vault ") { vault = String(part.dropFirst(6)) }
            if part.hasPrefix("field ") { field = String(part.dropFirst(6)) }
        }
        let bits = [field, vault.map { "\($0) vault" }].compactMap { $0 }
        return bits.isEmpty ? d : bits.joined(separator: " · ")
    }

    /// Why, as the caller gave it.
    var why: String? {
        if let landed { return landed.summary }
        guard let r = reason, !r.isEmpty else { return nil }
        return reasonSource == "claude" ? "Latest step: \(r)" : "“\(r)”"
    }

    var kindLabel: String {
        switch kind {
        case "op": return "1Password"
        case "agent": return "SSH key"
        case "config": return "Configuration"
        default: return kind
        }
    }

    enum State { case running, ok, failed, info }

    var state: State {
        guard let o = outcome, !o.isEmpty else { return .running }
        if o == "ok" { return .ok }
        if o.hasPrefix("exit") || o.hasPrefix("error") { return .failed }
        return .info
    }

    var outcomeLabel: String {
        switch state {
        case .running: return kind == "op" ? "Waiting for 1Password" : "Running"
        case .ok: return "Done"
        case .failed, .info: return (outcome ?? "").prefix(1).uppercased() + (outcome ?? "").dropFirst()
        }
    }

    var durationLabel: String? {
        guard let ms = durationMS, ms > 0 else { return nil }
        return ms < 1000 ? "\(ms) ms" : String(format: "%.1f s", Double(ms) / 1000)
    }
}

extension Entry {
    /// Whether a search for q should find this.
    func matches(_ q: String) -> Bool {
        var texts: [String] = [subject, caller, requester]
        if let reason { texts.append(reason) }
        if let outcome { texts.append(outcome) }
        if let landed {
            texts.append(landed.revision)
            texts += landed.changes ?? []
            texts += landed.updates ?? []
        }
        return texts.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    init(landed: ConfigSync.Landed) {
        // Requests count up from 1, so a negative ID can't be one of theirs.
        self.init(id: -Int(max(1, landed.date.timeIntervalSince1970)), time: landed.installedAt, kind: "config", caller: "",
                  subject: landed.commits.first?.1 ?? "Routine updates", outcome: "ok", landed: landed)
    }
}

extension ConfigSync.Landed {
    /// What came along with the headline change: "Landed · updated rex, iso".
    var summary: String {
        guard let updates, !updates.isEmpty else { return "Landed" }
        return "Landed · updated \(updates.joined(separator: ", "))"
    }
}

enum Formatting {
    private static let clock: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    private static let weekday: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE"; return f
    }()
    private static let day: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MMM d"; return f
    }()
    private static let full: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .medium; return f
    }()

    /// Compact time for a list row: "now", "4m", "14:17", "Tue", "Nov 25".
    static func short(_ d: Date, now: Date = Date()) -> String {
        let s = now.timeIntervalSince(d)
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return clock.string(from: d) }
        if s < 6 * 86400 { return weekday.string(from: d) }
        return day.string(from: d)
    }

    /// Time for a row under a day heading: relative within the hour,
    /// else the clock time, since the heading already names the day.
    static func clock(_ d: Date, now: Date = Date()) -> String {
        let s = now.timeIntervalSince(d)
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        return clock.string(from: d)
    }

    static func long(_ d: Date) -> String { full.string(from: d) }

    /// "just now", "4 min ago", "2 hr ago", "3 days ago".
    static func ago(_ d: Date, now: Date = Date()) -> String {
        let s = now.timeIntervalSince(d)
        if s < 60 { return "just now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        if s < 86400 { return "\(Int(s / 3600)) hr ago" }
        let days = Int(s / 86400)
        return days == 1 ? "yesterday" : "\(days) days ago"
    }

    /// Section a list by day: "Today", "Yesterday", "Tuesday", "Nov 25".
    static func dayHeading(_ d: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        if now.timeIntervalSince(d) < 6 * 86400 {
            let f = DateFormatter(); f.dateFormat = "EEEE"; return f.string(from: d)
        }
        return day.string(from: d)
    }
}
