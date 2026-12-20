import SwiftUI

/// Top of the main screen: where the text goes and in what state.
struct StatusCard: View {
    @Environment(\.theme) private var theme
    let target: ActiveTargetDisplay
    let link: String
    let linked: Bool
    let focus: String?
    let chat: Bool
    let status: VozKeyProtocol.Status?

    var body: some View {
        VKCard {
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
                .foregroundStyle(theme.palette.text)
                .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.name).font(theme.fonts.headline).foregroundStyle(theme.palette.text)
                    HStack(spacing: 6) {
                        Circle().fill(linked ? theme.palette.success : theme.palette.secondaryText).frame(width: 8, height: 8)
                        Text(link)
                    }
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("linkState")
                    Label(focus ?? String(localized: "Sin app en foco"), systemImage: "macwindow")
                        .font(theme.fonts.label)
                        .foregroundStyle(focus == nil ? theme.palette.tertiaryText : theme.palette.text)
                        .lineLimit(1)
                        .accessibilityIdentifier("activeFocus")
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.palette.tertiaryText)
            }
            if chat || status?.asleep == true || status?.pairingOpen == true {
                HStack(spacing: 8) {
                    if chat {
                        VKBadge(text: String(localized: "Chat"), symbol: "bubble.left.fill", tint: theme.palette.accent)
                    }
                    if status?.asleep == true {
                        VKBadge(text: String(localized: "En reposo"), symbol: "moon.zzz.fill")
                            .accessibilityIdentifier("asleep")
                    }
                    if let status, status.pairingOpen {
                        PairingCountdown(status: status)
                            .font(theme.fonts.caption)
                            .foregroundStyle(theme.palette.warning)
                    }
                }
            }
        }
        }
    }
}
