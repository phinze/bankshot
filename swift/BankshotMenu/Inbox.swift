import AppKit
import SwiftUI

/// What needs Paul, above the log. Today that's one thing: a configuration
/// update the sync has built and is waiting to install. Shown only while
/// there is something (plus a short "installed" confirmation afterwards).
struct InboxSection: View {
    @ObservedObject var store: ActivityStore

    var body: some View {
        if let offer = store.sync.offer {
            UpdateCard(store: store, offer: offer)
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
            Divider()
        } else if let installed = justInstalled {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                Text(installed).font(.system(size: 12))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            Divider()
        }
    }

    /// "Installed acd3e707…" for a few minutes after an install finishes, so
    /// the card doesn't just vanish without saying how it went.
    private var justInstalled: String? {
        guard let s = store.sync.status, s.phase == "current", s.message.hasPrefix("Installed"),
              Date().timeIntervalSince(s.date) < 180 else { return nil }
        return s.message
    }
}

private struct UpdateCard: View {
    @ObservedObject var store: ActivityStore
    let offer: ConfigSync.Offer

    private let maxCommits = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(LinearGradient(colors: [Color(red: 0.55, green: 0.36, blue: 0.96).opacity(0.8),
                                                      Color(red: 0.55, green: 0.36, blue: 0.96)],
                                             startPoint: .top, endPoint: .bottom))
                    Image(systemName: "arrow.down")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Configuration update").font(.system(size: 13, weight: .semibold))
                    Text(subtitle).font(.system(size: 11)).foregroundColor(.secondary)
                }
                Spacer(minLength: 6)
                InstallButton(store: store)
            }

            if !offer.commits.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(offer.commits.prefix(maxCommits).enumerated()), id: \.offset) { _, c in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(c.0)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(.secondary)
                            Text(c.1)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    if offer.commits.count > maxCommits {
                        Text("and \(offer.commits.count - maxCommits) more")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.leading, 38)
            }

            if let note {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: note.symbol)
                    Text(note.text).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11))
                .foregroundColor(note.color)
                .padding(.leading, 38)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.accentColor.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.18))
        )
    }

    private var subtitle: String {
        var parts = [offer.shortRevision]
        if let built = offer.builtDate { parts.append("built \(Formatting.ago(built))") }
        return parts.joined(separator: " · ")
    }

    private struct Note { let symbol: String; let text: String; let color: Color }

    /// What the sync last said, when it matters for this offer.
    private var note: Note? {
        if let err = store.syncError {
            return Note(symbol: "exclamationmark.triangle.fill", text: err, color: .orange)
        }
        guard let s = store.sync.status else { return nil }
        switch s.phase {
        case "awaiting-auth":
            return Note(symbol: "touchid", text: "Approve with Touch ID", color: .accentColor)
        case "activating":
            return Note(symbol: "gearshape.2", text: "Installing in the background", color: .secondary)
        case "deferred":
            // The sync writes for a terminal; the Install button is right here.
            let text = s.message.hasPrefix("Authentication cancelled")
                ? "Touch ID was cancelled. The update is still waiting."
                : s.message
            return Note(symbol: "clock.badge.exclamationmark", text: text, color: .orange)
        case "failed":
            return Note(symbol: "xmark.octagon.fill", text: s.message, color: .red)
        default:
            return nil
        }
    }
}

/// A small filled button, drawn in SwiftUI so it renders offscreen too.
private struct InstallButton: View {
    @ObservedObject var store: ActivityStore

    var body: some View {
        Button(action: store.install) {
            HStack(spacing: 5) {
                if store.installing {
                    ProgressView().controlSize(.small).scaleEffect(0.55).frame(width: 10, height: 10)
                        .colorInvert().brightness(1)
                }
                Text(store.installing ? "Installing" : "Install")
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.accentColor.opacity(store.installing ? 0.55 : 1)))
        }
        .buttonStyle(.plain)
        .disabled(store.installing)
        .help("Runs nix-config-sync install, which asks for Touch ID")
    }
}
