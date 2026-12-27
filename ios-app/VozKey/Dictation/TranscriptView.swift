import SwiftUI

/// The text under the status card, laid out like song lyrics: the current phrase on top
/// (the live transcript while listening, else the last dictation), earlier ones below,
/// fading as they get older.
struct TranscriptView: View {
    let idle: Bool
    let transcript: String
    let history: [HistoryEntry]
    let placeholder: String
    var targets: [VozKeyProtocol.Target] = []
    @Environment(\.theme) private var theme

    private var past: ArraySlice<HistoryEntry> { history.dropFirst(idle ? 1 : 0).prefix(6) }

    /// A Comando de voz shows with the command symbol, as in the Historial.
    @ViewBuilder private func row(_ entry: HistoryEntry) -> some View {
        if entry.command != nil {
            Label(entry.text, systemImage: "command")
        } else if entry.ayudante == true {
            Label(entry.text, systemImage: "sparkles")
        } else {
            Text(entry.text)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                current
                    .font(theme.fonts.transcript)
                    .accessibilityIdentifier("transcript")
                ForEach(Array(past.enumerated()), id: \.element.id) { index, entry in
                    row(entry)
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
            Text(VoiceCommand.highlighted(transcript, targets: targets)).foregroundStyle(theme.palette.text)
        } else if let last = history.first {
            row(last).foregroundStyle(theme.palette.text)
                .id(last.id)
                .transition(.move(edge: .top).combined(with: .opacity))
        } else {
            Text(placeholder).foregroundStyle(theme.palette.tertiaryText)
        }
    }
}

extension VoiceCommand {
    /// `text` with abbreviations in yellow, a «procesa» in purple, and a leading «VozKey» (written right),
    /// a leading «dile a <objetivo>» and the trailing command, if any, in the accent color.
    static func highlighted(_ heard: String, abbreviations: [Abbreviation] = AbbreviationStore.shared.items,
                            targets: [VozKeyProtocol.Target] = [], lexicon: CommandLexicon = .current) -> AttributedString {
        let text = Ayudante.named(heard, lexicon: lexicon)
        var out = AttributedString(text)
        func range(_ span: Range<Int>) -> Range<AttributedString.Index> {
            out.characters.index(out.startIndex, offsetBy: span.lowerBound)
                ..< out.characters.index(out.startIndex, offsetBy: span.upperBound)
        }
        for span in Abbreviation.spans(text, abbreviations) {
            out[range(span)].foregroundColor = .yellow
        }
        if let name = Ayudante.nameSpan(in: text, lexicon: lexicon) {
            out[range(name)].foregroundColor = .accentColor
            out[range(name)].inlinePresentationIntent = .stronglyEmphasized
        }
        let directed = directed(text, targets: targets, lexicon: lexicon)
        if let directed {
            out[range(directed.span)].foregroundColor = .accentColor
            out[range(directed.span)].inlinePresentationIntent = .stronglyEmphasized
        }
        // «Procesa» opens the message, which comes after a «dile a».
        let offset = directed?.messageStart ?? 0
        if let ask = askSpan(in: String(text.dropFirst(offset)), lexicon: lexicon) {
            let span = (ask.lowerBound + offset)..<(ask.upperBound + offset)
            out[range(span)].foregroundColor = .purple
            out[range(span)].inlinePresentationIntent = .stronglyEmphasized
        }
        if let span = parseChain(text, lexicon: lexicon)?.span {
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
