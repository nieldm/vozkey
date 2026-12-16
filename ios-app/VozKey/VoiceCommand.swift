import Foundation

/// Spoken commands recognized at the end of a finalized dictation segment.
enum VoiceCommand: Equatable {
    /// "enviar": send what was heard so far and keep listening.
    case send
    /// "borrar": discard what was heard so far and keep listening.
    case clear

    private static let words: [String: VoiceCommand] = ["enviar": .send, "envía": .send, "envia": .send,
                                                        "borrar": .clear, "borra": .clear]

    /// If `text` ends with a command word, returns it and the text before it, trimmed.
    /// Case, accents on the command and trailing punctuation are ignored.
    static func parse(_ text: String) -> (command: VoiceCommand, before: String)? {
        // Only trailing punctuation goes: a leading "¿" or "¡" belongs to the text.
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[\s\p{P}]+$"#, with: "", options: .regularExpression)
        let lastWordStart = trimmed.lastIndex(where: { $0.isWhitespace }).map { trimmed.index(after: $0) }
            ?? trimmed.startIndex
        let word = trimmed[lastWordStart...].lowercased()
        guard let command = words[word] else { return nil }
        let before = trimmed[..<lastWordStart]
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[,;:]+$"#, with: "", options: .regularExpression)
        return (command, before)
    }
}
