import SwiftUI

/// The text under the status card, laid out like song lyrics: the current phrase on top
/// (the live transcript while listening, else the last dictation), earlier ones below,
/// fading as they get older.
struct TranscriptView: View {
    let idle: Bool
    let transcript: String
    let history: [HistoryEntry]
    let placeholder: String
    @Environment(\.theme) private var theme

    private var past: ArraySlice<HistoryEntry> { history.dropFirst(idle ? 1 : 0).prefix(6) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                current
                    .font(theme.fonts.transcript)
                    .accessibilityIdentifier("transcript")
                ForEach(Array(past.enumerated()), id: \.element.id) { index, entry in
                    Text(entry.text)
                        .font(theme.fonts.body)
                        .foregroundStyle(theme.palette.secondaryText)
                        .opacity(0.6 - Double(index) * 0.09)
                        .lineLimit(3)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .animation(.spring(duration: 0.4), value: history.first?.id)
        }
    }

    @ViewBuilder private var current: some View {
        if !idle {
            Text(VoiceCommand.highlighted(transcript)).foregroundStyle(theme.palette.text)
        } else if let last = history.first {
            Text(last.text).foregroundStyle(theme.palette.text)
                .id(last.id)
                .transition(.move(edge: .top).combined(with: .opacity))
        } else {
            Text(placeholder).foregroundStyle(theme.palette.tertiaryText)
        }
    }
}

extension VoiceCommand {
    /// `text` with abbreviations in yellow and the trailing command, if any, in the accent color.
    static func highlighted(_ text: String, abbreviations: [Abbreviation] = AbbreviationStore.shared.items)
        -> AttributedString {
        var out = AttributedString(text)
        func range(_ span: Range<Int>) -> Range<AttributedString.Index> {
            out.characters.index(out.startIndex, offsetBy: span.lowerBound)
                ..< out.characters.index(out.startIndex, offsetBy: span.upperBound)
        }
        for span in Abbreviation.spans(text, abbreviations) {
            out[range(span)].foregroundColor = .yellow
        }
        if let span = parseChain(text)?.span {
            out[range(span)].foregroundColor = .accentColor
            out[range(span)].inlinePresentationIntent = .stronglyEmphasized
        }
        return out
    }
}

/// Which model wrote the last dictation and how long its final text took. Hidden in Settings.
struct LatencyLabel: View {
    @Environment(\.theme) private var theme
    let latency: (model: SpeechModel, duration: Duration)?
    var settings = DictationSettings.shared

    var body: some View {
        if settings.showLatency, let latency {
            Text("\(latency.model.name) · \(latency.duration.formatted(.units(allowed: [.seconds, .milliseconds], width: .abbreviated)))")
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
                .accessibilityIdentifier("latency")
        }
    }
}
