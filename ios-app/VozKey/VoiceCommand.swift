import Foundation

/// Spoken commands recognized at the end of a finalized dictation segment.
enum VoiceCommand: Equatable {
    /// "enviar": send what was heard so far and keep listening.
    case send
    /// "borrar": discard what was heard so far.
    case clear
    /// "intro" / "escape": send what was heard, then that key.
    case key(VozKeyProtocol.SpecialKey)
    /// "cambiar a <destino>": send what was heard, then switch the active target.
    case switchTo(String)

    private static let words: [String: VoiceCommand] = [
        "enviar": .send, "envia": .send,
        "borrar": .clear, "borra": .clear,
        "intro": .key(.enter), "enter": .key(.enter),
        "escape": .key(.escape),
    ]

    /// If `text` ends with a command, returns it and the text before it, trimmed.
    /// Case, accents and trailing punctuation are ignored.
    static func parse(_ text: String) -> (command: VoiceCommand, before: String)? {
        // Only trailing punctuation goes: a leading "¿" or "¡" belongs to the text.
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[\s\p{P}]+$"#, with: "", options: .regularExpression)

        if let m = trimmed.range(of: #"(^|\s)cambia(r)?\s+a(l)?\s+\S.*$"#,
                                 options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) {
            let phrase = trimmed[m].trimmingCharacters(in: .whitespaces)
            let spoken = phrase.replacingOccurrences(of: #"^\S+\s+\S+\s+"#, with: "", options: .regularExpression)
            return (.switchTo(spoken), clean(trimmed[..<m.lowerBound]))
        }

        let lastWordStart = trimmed.lastIndex(where: { $0.isWhitespace }).map { trimmed.index(after: $0) }
            ?? trimmed.startIndex
        guard let command = words[fold(trimmed[lastWordStart...])] else { return nil }
        return (command, clean(trimmed[..<lastWordStart]))
    }

    /// The target id a spoken name refers to: "todos", a slot's name, "hueco N", or "usb".
    static func resolve(_ spoken: String, in targets: [VozKeyProtocol.Target]) -> UInt8? {
        let s = fold(spoken).replacingOccurrences(of: #"^(el|la|los|las)\s+"#, with: "", options: .regularExpression)
        if ["todos", "todas", "broadcast"].contains(s) { return VozKeyProtocol.broadcastTarget }
        if s == "usb" { return VozKeyProtocol.usbTarget }
        let numbers = ["1": 0, "uno": 0, "2": 1, "dos": 1, "3": 2, "tres": 2, "4": 3, "cuatro": 3]
        if s.hasPrefix("hueco "), let n = numbers[String(s.dropFirst(6))] { return UInt8(n) }
        let named = targets.filter { !$0.isUSB && !$0.name.isEmpty }
        return (named.first { fold($0.name) == s } ?? named.first { fold($0.name).contains(s) })?.id
    }

    private static func fold<S: StringProtocol>(_ s: S) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .replacingOccurrences(of: #"[\p{P}]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func clean<S: StringProtocol>(_ s: S) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[,;:]+$"#, with: "", options: .regularExpression)
    }
}
