import Foundation

/// Spoken commands recognized at the end of a finalized dictation segment.
enum VoiceCommand: Equatable {
    /// "enviar": send what was heard so far and keep listening.
    case send
    /// "borrar": discard what was heard so far.
    case clear
    /// "intro" / "escape": send what was heard, then that key.
    case key(VozKeyProtocol.SpecialKey)
    /// "cambiar a" / "switch to <target>": send what was heard, then switch the active target.
    case switchTo(String)
    /// "parar" / "dejar de escuchar": send what was heard and stop dictating.
    /// The phrases for every command but switchTo and shortcuts live in `VoiceCommandStore`.
    case stop
    /// A user shortcut ("cerrar app"): send what was heard, then press its combination.
    case shortcut(Shortcut)

    /// If `text` ends with a command, returns it and the text before it, trimmed.
    /// Case, accents and trailing punctuation are ignored.
    static func parse(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current),
                      phrases: [BuiltinCommand: [String]] = VoiceCommandStore.shared.phrases,
                      language: SpeechLanguage = .spanish)
        -> (command: VoiceCommand, before: String)? {
        match(text, shortcuts: shortcuts, phrases: phrases, language: language).map { ($0.command, $0.before) }
    }

    /// Every command at the end of `text`, in spoken order: "haz esto intro enviar" gives
    /// [intro, enviar] and "haz esto". "cambiar a" ends a chain (it takes the rest as the name),
    /// and "borrar" only counts alone, since it discards the text.
    static func parseChain(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current),
                           phrases: [BuiltinCommand: [String]] = VoiceCommandStore.shared.phrases,
                           language: SpeechLanguage = .spanish)
        -> (commands: [VoiceCommand], before: String, span: Range<Int>)? {
        var commands: [VoiceCommand] = []
        var before = text
        var start = 0
        var end = 0
        var rest = text
        while let m = match(rest, shortcuts: shortcuts, phrases: phrases, language: language) {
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
            return match(text, shortcuts: shortcuts, phrases: phrases, language: language).map { ([$0.command], $0.before, $0.span) }
        }
        return (commands, before, start..<end)
    }

    /// Like `parse`, plus where the command sits in `text` as character offsets, for highlighting.
    static func match(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current),
                      phrases: [BuiltinCommand: [String]] = VoiceCommandStore.shared.phrases,
                      language: SpeechLanguage = .spanish)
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
        // Built-in phrases, longest first. Those of several words go before "cambiar a", as
        // "dejar de escuchar" always did; single words after, so "cambiar a mac enviar" names "mac enviar".
        let builtins = phrases.flatMap { kind, list in kind.command.map { command in list.map { ($0, command) } } ?? [] }
            .sorted { $0.0.count > $1.0.count }
        let candidates = ordered.map { ($0.phrase, VoiceCommand.shortcut($0)) }
            + builtins.filter { $0.0.contains(" ") }
        if let m = tailMatch(candidates, in: trimmed, words: spokenWords, lead: lead) { return m }

        let switchPatterns: [String] = switch language {
        case .english: [#"(^|\s)switch\s+to\s+\S.*$"#]
        case .auto: [#"(^|\s)cambia(r)?\s+a(l)?\s+\S.*$"#, #"(^|\s)switch\s+to\s+\S.*$"#]
        default: [#"(^|\s)cambia(r)?\s+a(l)?\s+\S.*$"#]
        }
        for pattern in switchPatterns {
            guard let m = trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) else { continue }
            let phrase = trimmed[m].trimmingCharacters(in: .whitespaces)
            let spoken = phrase.replacingOccurrences(of: #"^\S+\s+\S+\s+"#, with: "", options: .regularExpression)
            let start = trimmed[..<m.lowerBound].count + (trimmed[m].first?.isWhitespace == true ? 1 : 0)
            return (.switchTo(spoken), clean(trimmed[..<m.lowerBound]), (lead + start)..<(lead + trimmed.count))
        }

        return tailMatch(builtins.filter { !$0.0.contains(" ") }, in: trimmed, words: spokenWords, lead: lead)
    }

    /// The first candidate whose phrase is the last words of `trimmed`, compared without case, accents or punctuation.
    private static func tailMatch(_ candidates: [(phrase: String, command: VoiceCommand)], in trimmed: String,
                                  words spokenWords: [Substring], lead: Int) -> (command: VoiceCommand, before: String, span: Range<Int>)? {
        for (phrase, command) in candidates {
            let words = fold(phrase).split(separator: " ")
            guard !words.isEmpty, words.count <= spokenWords.count else { continue }
            let tail = spokenWords.suffix(words.count)
            guard tail.map({ fold($0) }) == words.map(String.init), let first = tail.first else { continue }
            let start = trimmed[..<first.startIndex].count
            return (command, clean(trimmed[..<first.startIndex]), (lead + start)..<(lead + trimmed.count))
        }
        return nil
    }

    /// "Procesa, suma dos más dos" → "suma dos más dos": the request after a leading "procesa",
    /// empty when nothing follows it, nil when the text does not start with one of its phrases.
    static func question(in text: String, phrases: [BuiltinCommand: [String]] = VoiceCommandStore.shared.phrases) -> String? {
        guard let span = askSpan(in: text, phrases: phrases) else { return nil }
        return String(text.dropFirst(span.upperBound)).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
    }

    /// Where the leading "procesa" sits in `text`, as character offsets, for highlighting.
    static func askSpan(in text: String, phrases: [BuiltinCommand: [String]] = VoiceCommandStore.shared.phrases) -> Range<Int>? {
        let spoken = text.split(whereSeparator: \.isWhitespace)
        for phrase in phrases[.ask] ?? [] {
            let words = fold(phrase).split(separator: " ")
            guard !words.isEmpty, words.count <= spoken.count,
                  spoken.prefix(words.count).map({ fold($0) }) == words.map(String.init) else { continue }
            let first = spoken[0], last = spoken[words.count - 1]
            var end = last.endIndex
            while end > last.startIndex, text[text.index(before: end)].isPunctuation { end = text.index(before: end) }
            return text.distance(from: text.startIndex, to: first.startIndex)..<text.distance(from: text.startIndex, to: end)
        }
        return nil
    }

    /// A user shortcut, which takes the text heard before it.
    var isShortcut: Bool {
        if case .shortcut = self { true } else { false }
    }

    /// What the status line says once the command ran.
    var doneMessage: String {
        switch self {
        case .clear: String(localized: "Borrado")
        case .shortcut(let shortcut): shortcut.phrase
        case .switchTo: String(localized: "Destino cambiado")
        case .send, .key, .stop: String(localized: "Enviado")
        }
    }

    /// The target id a spoken name refers to: "todos", a slot's name, "hueco N", or "usb".
    static func resolve(_ spoken: String, in targets: [VozKeyProtocol.Target], language: SpeechLanguage = .spanish) -> UInt8? {
        let articles = language == .english ? #"^(the)\s+"# : #"^(el|la|los|las|the)\s+"#
        let s = fold(spoken).replacingOccurrences(of: articles, with: "", options: .regularExpression)
        if ["todos", "todas", "broadcast", "all", "everyone"].contains(s) { return VozKeyProtocol.broadcastTarget }
        if s == "usb" { return VozKeyProtocol.usbTarget }
        let numbers = ["1": 0, "one": 0, "uno": 0, "2": 1, "two": 1, "dos": 1, "3": 2, "three": 2, "tres": 2, "4": 3, "four": 3, "cuatro": 3]
        let prefixes = language == .english ? ["slot "] : ["hueco ", "slot "]
        for prefix in prefixes where s.hasPrefix(prefix) {
            if let n = numbers[String(s.dropFirst(prefix.count))] { return UInt8(n) }
        }
        let named = targets.filter { !$0.isUSB && !$0.name.isEmpty }
        return (named.first { fold($0.name) == s } ?? named.first { fold($0.name).contains(s) })?.id
    }

    static func fold<S: StringProtocol>(_ s: S) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .replacingOccurrences(of: #"[\p{P}]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func clean<S: StringProtocol>(_ s: S) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[\s,;:¿¡«(\"]+$"#, with: "", options: .regularExpression)
    }
}
