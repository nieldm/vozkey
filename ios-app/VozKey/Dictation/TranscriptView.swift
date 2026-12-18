import SwiftUI

/// The text under the status card: a hint while nothing was dictated, the transcript while
/// listening (abbreviations and the trailing command highlighted), then the last text sent.
struct TranscriptView: View {
    let idle: Bool
    let transcript: String
    let lastSent: String
    let placeholder: String
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            Group {
                if idle && lastSent.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(theme.palette.tertiaryText)
                } else {
                    Text(idle ? AttributedString(lastSent) : VoiceCommand.highlighted(transcript))
                        .foregroundStyle(idle ? theme.palette.secondaryText : theme.palette.text)
                }
            }
            .font(theme.fonts.transcript)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .accessibilityIdentifier("transcript")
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
        if let span = askSpan(in: text) {
            out[range(span)].foregroundColor = .purple
            out[range(span)].inlinePresentationIntent = .stronglyEmphasized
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
    var polish = PostProcessor.shared

    /// "Parakeet v3 · 0.4 s", plus "+ Qwen3 0.6B · 1.1 s" when the text was polished.
    private func label(_ latency: (model: SpeechModel, duration: Duration)) -> String {
        var text = "\(latency.model.name) · \(Self.format(latency.duration))"
        if polish.enabled, let run = polish.lastRun { text += " + \(run.model.name) · \(Self.format(run.duration))" }
        return text
    }

    private static func format(_ d: Duration) -> String {
        d.formatted(.units(allowed: [.seconds, .milliseconds], width: .abbreviated))
    }

    var body: some View {
        if settings.showLatency, let latency {
            Text(label(latency))
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
                .accessibilityIdentifier("latency")
        }
    }
}
