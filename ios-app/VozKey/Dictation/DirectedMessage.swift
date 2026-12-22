import Foundation

/// «Dile a Mac, hola, seguimos»: a message for one target, said at the start of a dictation.
/// It goes to that target without changing the active one.
struct DirectedMessage: Equatable {
    /// The target as it was said: «Mac», «hueco dos».
    let spoken: String
    /// The target it names, nil when no single target matches (an unknown name or «todos»).
    let target: UInt8?
    /// What follows the target, without the separating punctuation. Empty when nothing does.
    let message: String
    /// Where «Dile a <objetivo>» sits in the text, as character offsets, for highlighting.
    let span: Range<Int>
    /// Where `message` starts in the text, as a character offset.
    let messageStart: Int
}

extension VoiceCommand {
    /// Longest target, in words, tried after «dile a»: «hueco cuatro» or a slot name of a few words.
    private static let maxTargetWords = 4

    /// The «dile a <objetivo> <mensaje>» at the start of `text`, or nil when it does not start so.
    /// Speech recognition often joins it into «Dilia», which counts too.
    /// The target is the longest run of words that names one target; a comma ends it early.
    /// All the words after a leading «dile a», for a plugin to read its own names in them.
    static func directedWords(_ text: String) -> String? {
        guard let prefix = text.range(of: directedPrefix, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive])
        else { return nil }
        return String(text[prefix.upperBound...])
    }

    /// All the words after a leading «dile al agente» or «tell agent»: always for a plugin, never a hueco.
    static func agentWords(_ text: String) -> String? {
        guard let prefix = text.range(of: agentPrefix, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive])
        else { return nil }
        return String(text[prefix.upperBound...])
    }

    /// Starts with «dile a» or «dile al agente».
    static func isDirected(_ text: String) -> Bool { directedWords(text) != nil || agentWords(text) != nil }

    private static let agentPrefix = #"^\s*(d[ií](le\s+al|lial)\s+agente|tell\s+(the\s+)?agent)[\s,]+"#
    private static let directedPrefix = #"^\s*d[ií](le\s+a|lia)l?\s+"#

    static func directed(_ text: String, targets: [VozKeyProtocol.Target],
                         lexicon: CommandLexicon = .current) -> DirectedMessage? {
        guard let prefix = text.range(of: directedPrefix,
                                      options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) else { return nil }
        let start = text.distance(from: text.startIndex, to: text[prefix].firstIndex { !$0.isWhitespace } ?? prefix.lowerBound)
        let rest = text[prefix.upperBound...]
        let words = rest.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }

        // A word that ends in punctuation («Mac,») closes the target.
        let closing = words.firstIndex { $0.last?.isPunctuation == true }
        let longest = min(maxTargetWords, words.count, closing.map { $0 + 1 } ?? .max)
        func target(_ count: Int) -> UInt8? {
            let spoken = words.prefix(count).joined(separator: " ")
            guard let id = resolve(spoken, in: targets, lexicon: lexicon), VozKeyProtocol.isSingleTarget(id) else { return nil }
            return id
        }
        let count = (1...longest).reversed().first { target($0) != nil }
        let used = count ?? (closing.map { $0 + 1 } ?? 1)

        let last = words[used - 1]
        var end = last.endIndex
        while end > last.startIndex, text[text.index(before: end)].isPunctuation { end = text.index(before: end) }
        // Only the separator goes: «Mac, ¿vienes?» keeps «¿vienes?».
        let tail = text[last.endIndex...]
        let body = tail.drop { $0.isWhitespace || $0.isNewline || ",;:.".contains($0) }
        let message = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let messageStart = text.distance(from: text.startIndex, to: body.startIndex)
        return DirectedMessage(spoken: String(text[words[0].startIndex..<end]),
                               target: count.flatMap(target),
                               message: message,
                               span: start..<text.distance(from: text.startIndex, to: end),
                               messageStart: messageStart)
    }
}
