import AppKit
import SwiftUI

/// The rounded, tinted icon that says what kind of request a row is, in the
/// spirit of 1Password's item icons.
struct KindTile: View {
    let kind: String
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.78), tint], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(label)
    }

    private var label: String {
        switch kind {
        case "op": return "1Password"
        case "config": return "Configuration"
        default: return "SSH key"
        }
    }
    private var tint: Color {
        switch kind {
        case "op": return Color(red: 0.16, green: 0.45, blue: 0.95)
        case "config": return Color(red: 0.55, green: 0.36, blue: 0.96)
        default: return Color(red: 0.10, green: 0.62, blue: 0.56)
        }
    }
    private var symbol: String {
        switch kind {
        case "op": return "key.fill"
        case "config": return "arrow.down"
        default: return "terminal.fill"
        }
    }
}

/// How a request ended, as a compact colored label.
struct OutcomeLabel: View {
    let entry: Entry
    var body: some View {
        switch entry.state {
        case .running:
            HStack(spacing: 5) {
                ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 10, height: 10)
                Text(entry.outcomeLabel)
            }
            .foregroundColor(.orange)
        case .ok:
            Label(entry.outcomeLabel, systemImage: "checkmark.circle.fill")
                .foregroundColor(.green)
        case .failed:
            Label(entry.outcomeLabel, systemImage: "xmark.octagon.fill")
                .foregroundColor(.red)
        case .info:
            Label(entry.outcomeLabel, systemImage: "signature")
                .foregroundColor(.secondary)
        }
    }
}

/// A plain row button that highlights on hover, like a menu item.
struct HoverRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverRow(pressed: configuration.isPressed) { configuration.label }
    }

    private struct HoverRow<Label: View>: View {
        let pressed: Bool
        @ViewBuilder let label: () -> Label
        @State private var hovering = false

        var body: some View {
            label()
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(pressed ? 0.12 : (hovering ? 0.06 : 0)))
                )
                .onHover { hovering = $0 }
        }
    }
}
