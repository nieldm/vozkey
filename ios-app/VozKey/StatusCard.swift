import SwiftUI

/// Top of the main screen: where the text goes and in what state.
struct StatusCard: View {
    let target: ActiveTargetDisplay
    let link: String
    let linked: Bool
    let focus: String?
    let chat: Bool
    let status: VozKeyProtocol.Status?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Group {
                    if target.icon.isEmpty {
                        Image(systemName: target.symbol)
                    } else {
                        Text(target.icon)
                    }
                }
                .font(.title2)
                .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.name).font(.headline)
                    HStack(spacing: 6) {
                        Circle().fill(linked ? Color.green : Color.secondary).frame(width: 8, height: 8)
                        Text(link)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("linkState")
                    Label(focus ?? "Sin app en foco", systemImage: "macwindow")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(focus == nil ? .tertiary : .primary)
                        .lineLimit(1)
                        .accessibilityIdentifier("activeFocus")
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            if chat || status?.asleep == true || status?.pairingOpen == true {
                HStack(spacing: 8) {
                    if chat {
                        Badge(text: "Chat", symbol: "bubble.left.fill", tint: .blue)
                    }
                    if status?.asleep == true {
                        Badge(text: "En reposo", symbol: "moon.zzz.fill")
                            .accessibilityIdentifier("asleep")
                    }
                    if let status, status.pairingOpen {
                        PairingCountdown(status: status)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(.background.secondary))
    }
}

private struct Badge: View {
    let text: String
    let symbol: String
    var tint: Color = .secondary

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(tint)
            .background(Capsule().fill(tint.opacity(0.12)))
    }
}
