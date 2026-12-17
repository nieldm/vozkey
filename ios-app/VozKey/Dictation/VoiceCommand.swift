import Foundation
import SwiftUI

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
    /// "parar" / "dejar de escuchar": send what was heard and stop dictating.
    case stop
    /// A user shortcut ("cerrar app"): send what was heard, then press its combination.
    case shortcut(Shortcut)

    private static let words: [String: VoiceCommand] = [
        "enviar": .send, "envia": .send,
        "borrar": .clear, "borra": .clear,
        "intro": .key(.enter), "enter": .key(.enter),
        "escape": .key(.escape),
        "parar": .stop, "terminar": .stop,
    ]

    /// If `text` ends with a command, returns it and the text before it, trimmed.
    /// Case, accents and trailing punctuation are ignored.
    static func parse(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current))
        -> (command: VoiceCommand, before: String)? {
        match(text, shortcuts: shortcuts).map { ($0.command, $0.before) }
    }

    /// Every command at the end of `text`, in spoken order: "haz esto intro enviar" gives
    /// [intro, enviar] and "haz esto". "cambiar a" ends a chain (it takes the rest as the name),
    /// and "borrar" only counts alone, since it discards the text.
    static func parseChain(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current))
        -> (commands: [VoiceCommand], before: String, span: Range<Int>)? {
        var commands: [VoiceCommand] = []
        var before = text
        var start = 0
        var end = 0
        var rest = text
        while let m = match(rest, shortcuts: shortcuts) {
            if case .switchTo = m.command, !commands.isEmpty { break }
            commands.insert(m.command, at: 0)
            if commands.count == 1 { end = m.span.upperBound }
            start = m.span.lowerBound
            before = m.before
            rest = String(rest.prefix(m.span.lowerBound))
            if before.isEmpty { break }
        }
        guard !commands.isEmpty else { return nil }
        // "borrar" inside a chain is a word, not a command: only the last command counts.
        if commands.count > 1, commands.contains(.clear) {
            return match(text, shortcuts: shortcuts).map { ([$0.command], $0.before, $0.span) }
        }
        return (commands, before, start..<end)
    }

    /// Like `parse`, plus where the command sits in `text` as character offsets, for highlighting.
    static func match(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current))
        -> (command: VoiceCommand, before: String, span: Range<Int>)? {
        let lead = text.prefix { $0.isWhitespace || $0.isNewline }.count
        // Only trailing punctuation goes: a leading "¿" or "¡" belongs to the text.
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[\s\p{P}]+$"#, with: "", options: .regularExpression)

        // User shortcuts first, longest phrase first, so they can shadow a built-in word.
        let spokenWords = trimmed.split(whereSeparator: \.isWhitespace)
        // Same length: keep the given order (an app's own shortcut first).
        let ordered = shortcuts.enumerated().sorted {
            $0.element.phrase.count != $1.element.phrase.count
                ? $0.element.phrase.count > $1.element.phrase.count : $0.offset < $1.offset
        }.map(\.element)
        for shortcut in ordered {
            let phrase = fold(shortcut.phrase).split(separator: " ")
            guard !phrase.isEmpty, phrase.count <= spokenWords.count else { continue }
            let tail = spokenWords.suffix(phrase.count)
            guard tail.map({ fold($0) }) == phrase.map(String.init) else { continue }
            let start = trimmed[..<tail.first!.startIndex].count
            return (.shortcut(shortcut), clean(trimmed[..<tail.first!.startIndex]), (lead + start)..<(lead + trimmed.count))
        }

        if let m = trimmed.range(of: #"(^|\s)(deja(r)?|para(r)?) de escuchar$"#,
                                 options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) {
            let start = trimmed[..<m.lowerBound].count + (trimmed[m].first?.isWhitespace == true ? 1 : 0)
            return (.stop, clean(trimmed[..<m.lowerBound]), (lead + start)..<(lead + trimmed.count))
        }

        if let m = trimmed.range(of: #"(^|\s)cambia(r)?\s+a(l)?\s+\S.*$"#,
                                 options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) {
            let phrase = trimmed[m].trimmingCharacters(in: .whitespaces)
            let spoken = phrase.replacingOccurrences(of: #"^\S+\s+\S+\s+"#, with: "", options: .regularExpression)
            let start = trimmed[..<m.lowerBound].count + (trimmed[m].first?.isWhitespace == true ? 1 : 0)
            return (.switchTo(spoken), clean(trimmed[..<m.lowerBound]), (lead + start)..<(lead + trimmed.count))
        }

        let lastWordStart = trimmed.lastIndex(where: { $0.isWhitespace }).map { trimmed.index(after: $0) }
            ?? trimmed.startIndex
        guard let command = words[fold(trimmed[lastWordStart...])] else { return nil }
        let start = trimmed[..<lastWordStart].count
        return (command, clean(trimmed[..<lastWordStart]), (lead + start)..<(lead + trimmed.count))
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
            .replacingOccurrences(of: #"[\s,;:¿¡«(\"]+$"#, with: "", options: .regularExpression)
    }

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
