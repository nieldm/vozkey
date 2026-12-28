import Foundation

/// Spoken commands recognized at the end of a finalized dictation segment.
enum VoiceCommand: Codable, Hashable, Sendable {
    /// "publicar": send what was heard so far and keep listening.
    case send
    /// «VozKey descartar»: discard what was heard so far (it can be undone, see `ClearUndo`).
    case clear
    /// «deshacer», said alone: bring back what the last «VozKey descartar» discarded.
    case undo
    /// "intro" / "escape": send what was heard, then that key.
    case key(VozKeyProtocol.SpecialKey)
    /// "cambiar a" / "switch to <target>": send what was heard, then switch the active target.
    case switchTo(String)
    /// "parar" / "dejar de escuchar": send what was heard and stop dictating.
    /// The phrases for every command but switchTo and shortcuts live in `VoiceCommandStore`.
    case stop
    /// A user shortcut ("cerrar app"): send what was heard, then press its combination.
    case shortcut(Shortcut)
    /// An action of a Plugin, run through `PluginRegistry`: send what was heard, then run it.
    case plugin(PluginID, PluginActionID, args: PluginArgs)

    /// If `text` ends with a command, returns it and the text before it, trimmed.
    /// Case, accents and trailing punctuation are ignored.
    static func parse(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current),
                      lexicon: CommandLexicon = .current)
        -> (command: VoiceCommand, before: String)? {
        match(text, shortcuts: shortcuts, lexicon: lexicon).map { ($0.command, $0.before) }
    }

    /// Every command at the end of `text`, in spoken order: "haz esto intro publicar" gives
    /// [intro, publicar] and "haz esto". "cambiar a" ends a chain (it takes the rest as the name),
    /// and "descartar" only counts alone, since it discards the text.
    static func parseChain(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current),
                           lexicon: CommandLexicon = .current)
        -> (commands: [VoiceCommand], before: String, span: Range<Int>)? {
        var commands: [VoiceCommand] = []
        var before = text
        var start = 0
        var end = 0
        var rest = text
        while let m = match(rest, shortcuts: shortcuts, lexicon: lexicon) {
            if case .switchTo = m.command, !commands.isEmpty { break }
            commands.insert(m.command, at: 0)
            if commands.count == 1 { end = m.span.upperBound }
            start = m.span.lowerBound
            before = m.before
            rest = String(rest.prefix(m.span.lowerBound))
            if before.isEmpty { break }
        }
        guard !commands.isEmpty else { return nil }
        // "descartar" inside a chain is a word, not a command: only the last command counts.
        if commands.count > 1, commands.contains(.clear) {
            return match(text, shortcuts: shortcuts, lexicon: lexicon).map { ([$0.command], $0.before, $0.span) }
        }
        return (commands, before, start..<end)
    }

    /// Like `parse`, plus where the command sits in `text` as character offsets, for highlighting.
    static func match(_ text: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current),
                      lexicon: CommandLexicon = .current)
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
        // "dejar de escuchar" always did; single words after, so "cambiar a mac publicar" names "mac publicar".
        if isUndo(trimmed, lexicon: lexicon) { return (.undo, "", lead..<(lead + trimmed.count)) }
        let builtins = lexicon.phrases.flatMap { kind, list in
            kind.command.map { command in command == .undo ? [] : list.map { ($0, command) } } ?? []
        }.sorted { $0.0.count > $1.0.count }
        // «VozKey, …» is a question for the Ayudante: only «publicar», «parar» and «VozKey descartar» end it, so a
        // command it asks about («¿cómo pulso intro?») is never run by being named. «VozKey descartar» alone clears.
        if let asked = Ayudante.question(in: trimmed, lexicon: lexicon) {
            // «VozKey expulsar teclado»: the name and exactly a shortcut or a key is that command, not a question.
            let keys = builtins.filter { [.key(.enter), .key(.escape)].contains($0.1) }
            if let named = (ordered.map { ($0.phrase, VoiceCommand.shortcut($0)) } + keys).first(where: { fold($0.0) == fold(asked) }),
               !fold(asked).isEmpty {
                return (named.1, "", lead..<(lead + trimmed.count))
            }
            return tailMatch(builtins.filter { [.send, .stop, .clear].contains($0.1) }, in: trimmed, words: spokenWords, lead: lead)
        }
        let candidates = ordered.map { ($0.phrase, VoiceCommand.shortcut($0)) }
            + builtins.filter { $0.0.contains(" ") }
        if let m = tailMatch(candidates, in: trimmed, words: spokenWords, lead: lead) { return m }

        for pattern in lexicon.grammars.map(\.switchPattern) {
            guard let m = trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) else { continue }
            let phrase = trimmed[m].trimmingCharacters(in: .whitespaces)
            let spoken = phrase.replacingOccurrences(of: #"^\S+\s+\S+\s+"#, with: "", options: .regularExpression)
            let start = trimmed[..<m.lowerBound].count + (trimmed[m].first?.isWhitespace == true ? 1 : 0)
            return (.switchTo(spoken), clean(trimmed[..<m.lowerBound]), (lead + start)..<(lead + trimmed.count))
        }

        if let m = tailMatch(builtins.filter { !$0.0.contains(" ") }, in: trimmed, words: spokenWords, lead: lead) { return m }

        // «dile a <nombre> …» is a message: what follows the name is never a plugin's argument (#57).
        if isDirected(trimmed) { return nil }

        // Plugins last, longest phrase first (same length: in the given order), so no plugin can take
        // a built-in command or a shortcut.
        let plugins = lexicon.plugins.enumerated().sorted {
            $0.element.phrase.count != $1.element.phrase.count ? $0.element.phrase.count > $1.element.phrase.count : $0.offset < $1.offset
        }.map(\.element)
        for plugin in plugins {
            guard let m = tailMatch([(plugin.phrase, plugin.command)], in: trimmed, words: spokenWords, lead: lead) else { continue }
            guard plugin.takesText, case let .plugin(id, action, args) = m.command else { return m }
            guard plugin.accepts(m.before) else { continue }
            // The words before the phrase are the command's text: they are not typed.
            return (.plugin(id, action, args: args.merging(["text": m.before]) { $1 }), "", lead..<m.span.upperBound)
        }
        return nil
    }

    /// «deshacer» only counts said alone, so a dictation that ends in the word keeps it.
    private static func isUndo(_ trimmed: String, lexicon: CommandLexicon) -> Bool {
        !trimmed.isEmpty && (lexicon.phrases[.undo] ?? []).contains { fold($0) == fold(trimmed) }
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
    static func question(in text: String, lexicon: CommandLexicon = .current) -> String? {
        guard let span = askSpan(in: text, lexicon: lexicon) else { return nil }
        return String(text.dropFirst(span.upperBound)).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
    }

    /// Where the leading "procesa" sits in `text`, as character offsets, for highlighting.
    static func askSpan(in text: String, lexicon: CommandLexicon = .current) -> Range<Int>? {
        let spoken = text.split(whereSeparator: \.isWhitespace)
        for phrase in lexicon.phrases[.ask] ?? [] {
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

    /// Keys, a change of target and an Atajo act on an Ordenador, so only through the board.
    var needsBoard: Bool {
        switch self {
        case .key, .switchTo, .shortcut: true
        case .send, .clear, .undo, .stop, .plugin: false
        }
    }

    /// What the status line says once the command ran.
    var doneMessage: String {
        switch self {
        case .clear: String(localized: "Descartado")
        case .undo: String(localized: "Restaurado")
        case .shortcut(let shortcut): shortcut.phrase
        case .plugin: phrase()
        case .switchTo: String(localized: "Destino cambiado")
        case .send, .key, .stop: String(localized: "Enviado")
        }
    }

    /// The target id a spoken name refers to: «todos», a slot's name, «hueco N» or «usb»
    /// (in English «all», «slot N»), with or without an article.
    static func resolve(_ spoken: String, in targets: [VozKeyProtocol.Target], lexicon: CommandLexicon = .current) -> UInt8? {
        let grammars = lexicon.grammars
        let articles = grammars.flatMap(\.articles).joined(separator: "|")
        let s = fold(spoken).replacingOccurrences(of: #"^(\#(articles))\s+"#, with: "", options: .regularExpression)
        if s == "broadcast" || grammars.contains(where: { $0.allWords.contains(s) }) { return VozKeyProtocol.broadcastTarget }
        if s == "usb" { return VozKeyProtocol.usbTarget }
        for grammar in grammars where s.hasPrefix(grammar.slotWord + " ") {
            let n = String(s.dropFirst(grammar.slotWord.count + 1))
            if let i = grammar.numbers.firstIndex(of: n) ?? Int(n).map({ $0 - 1 }), (0..<4).contains(i) { return UInt8(i) }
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

extension VoiceCommand {
    /// A plugin command's first phrase, after the text it took: «pon Malamente en spotify».
    private static func pluginPhrase(_ id: PluginID, _ action: PluginActionID, _ args: PluginArgs,
                                     lexicon: CommandLexicon, plugins: PluginRegistry) -> String {
        let command = plugins.voiceCommands(of: id).first {
            $0.action == action && ($0.takesText ? args.filter { $0.key != "text" } : args) == $0.args
        }
        let spoken = command.flatMap { command in lexicon.grammars.lazy.compactMap { command[grammar: $0].first }.first }
        guard let spoken else { return "\(plugins.plugin(id)?.name ?? id.rawValue): \(action.rawValue)" }
        guard command?.takesText == true, let text = args["text"], !text.isEmpty else { return spoken }
        return "\(text) \(spoken)"
    }

    /// The words that say this command, as the Historial shows it: «cambiar a mac», «intro».
    func phrase(in lexicon: CommandLexicon = .current, plugins: PluginRegistry = .shared) -> String {
        func builtin(_ kind: BuiltinCommand) -> String { lexicon.phrases[kind]?.first ?? kind.name }
        switch self {
        case .send: return builtin(.send)
        case .clear: return builtin(.clear)
        case .undo: return builtin(.undo)
        case .stop: return builtin(.stop)
        case .key(.enter): return builtin(.enter)
        case .key(.escape): return builtin(.escape)
        case .key(.backspace): return "⌫"
        case .switchTo(let spoken): return "\(lexicon.grammars.first?.switchWords ?? "cambiar a") \(spoken)"
        case .shortcut(let shortcut): return shortcut.phrase
        case let .plugin(id, action, args): return Self.pluginPhrase(id, action, args, lexicon: lexicon, plugins: plugins)
        }
    }

    /// Running it again from the Historial does something: «publicar», «descartar», «deshacer» and «parar» only act on a dictation.
    var canRepeat: Bool {
        switch self {
        case .key, .switchTo, .shortcut, .plugin: true
        case .send, .clear, .undo, .stop: false
        }
    }
}
