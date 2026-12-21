import Foundation

/// Everything that makes spoken commands depend on the language: the phrases of the built-in
/// commands and the grammar of «cambiar a» / «switch to» and of target names («hueco dos»,
/// «slot two», «la Deck», «the Deck»). One value, passed whole, so no caller can get the phrases
/// of one language and the grammar of another.
struct CommandLexicon: Equatable, Sendable {
    /// The grammar of one spoken language.
    enum Grammar: CaseIterable, Sendable {
        case spanish, english

        /// «cambiar a <destino>», as a regex over the end of the text.
        var switchPattern: String {
            switch self {
            case .spanish: #"(^|\s)cambia(r)?\s+a(l)?\s+\S.*$"#
            case .english: #"(^|\s)switch\s+to\s+\S.*$"#
            }
        }

        var articles: [String] {
            switch self {
            case .spanish: ["el", "la", "los", "las"]
            case .english: ["the"]
            }
        }

        /// The words of «cambiar a <destino>», as written in the Historial.
        var switchWords: String {
            switch self {
            case .spanish: "cambiar a"
            case .english: "switch to"
            }
        }

        /// The word before a slot number: «hueco dos».
        var slotWord: String {
            switch self {
            case .spanish: "hueco"
            case .english: "slot"
            }
        }

        /// Words for every target at once.
        var allWords: [String] {
            switch self {
            case .spanish: ["todos", "todas"]
            case .english: ["all", "everyone"]
            }
        }

        /// Slot numbers as words, from one.
        var numbers: [String] {
            switch self {
            case .spanish: ["uno", "dos", "tres", "cuatro"]
            case .english: ["one", "two", "three", "four"]
            }
        }
    }

    var phrases: [BuiltinCommand: [String]]
    var grammars: [Grammar]

    /// The grammars a dictation language speaks: Automático hears Spanish and English; the
    /// languages with no command words of their own use the Spanish ones.
    static func grammars(for language: SpeechLanguage) -> [Grammar] {
        switch language {
        case .english: [.english]
        case .auto: [.spanish, .english]
        default: [.spanish]
        }
    }

    /// The lexicon for `language`, with the phrases saved in `store`.
    static func `for`(_ language: SpeechLanguage, store: VoiceCommandStore = .shared) -> CommandLexicon {
        CommandLexicon(phrases: store.phrases(for: language), grammars: grammars(for: language))
    }

    /// The lexicon of the dictation language chosen in Ajustes.
    static var current: CommandLexicon { .for(DictationSettings.shared.language) }
}

extension PluginVoiceCommand {
    /// The phrases said in `grammar`.
    func phrases(_ grammar: CommandLexicon.Grammar) -> [String] {
        switch grammar {
        case .spanish: spanish
        case .english: english
        }
    }
}
