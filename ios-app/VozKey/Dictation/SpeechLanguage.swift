import Foundation

/// The language you mostly speak. Words from another language (English terms in Spanish) still
/// come through: the polish prompt keeps them, and Auto lets the models choose per phrase.
nonisolated enum SpeechLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto, spanish = "es", english = "en", portuguese = "pt", french = "fr", italian = "it", german = "de"

    var id: Self { self }

    var name: String {
        switch self {
        case .auto: String(localized: "Automático")
        case .spanish: String(localized: "Español")
        case .english: String(localized: "Inglés")
        case .portuguese: String(localized: "Portugués")
        case .french: String(localized: "Francés")
        case .italian: String(localized: "Italiano")
        case .german: String(localized: "Alemán")
        }
    }

    /// The ISO code Parakeet and Whisper take; nil lets them detect it.
    var code: String? { self == .auto ? nil : rawValue }

    /// Whether the default prompts go out in English: when dictating English, or in Auto with the app in English.
    /// Other languages keep the Spanish prompts, which name the language through `{idioma}`.
    var promptsInEnglish: Bool {
        switch self {
        case .english: true
        case .auto: Bundle.main.preferredLocalizations.first == "en"
        default: false
        }
    }

    /// Apple's dictation needs one locale: Auto uses the iPhone's language.
    var locale: Locale {
        switch self {
        case .auto: Locale.current
        case .spanish: Locale(identifier: "es-ES")
        case .english: Locale(identifier: "en-US")
        case .portuguese: Locale(identifier: "pt-BR")
        case .french: Locale(identifier: "fr-FR")
        case .italian: Locale(identifier: "it-IT")
        case .german: Locale(identifier: "de-DE")
        }
    }

    /// What `{idioma}` becomes in the prompts.
    var promptName: String {
        switch self {
        case .auto: promptsInEnglish ? "the same language as the text" : "el mismo idioma del texto"
        case .spanish: "español"
        case .english: "English"
        default: name.lowercased()
        }
    }

    /// Added after every prompt so English terms are not translated away.
    var mixingNote: String {
        switch self {
        case .auto: promptsInEnglish ? "The text may mix languages: do not translate anything."
            : "El texto puede mezclar idiomas: no traduzcas nada."
        case .english: "The text may include words in other languages: keep them as they are."
        default: "El texto puede mezclar \(promptName) con palabras en inglés: déjalas tal cual, sin traducirlas."
        }
    }

    /// `{idioma}` replaced and the mixing note added.
    func instructions(from prompt: String) -> String {
        prompt.replacingOccurrences(of: "{idioma}", with: promptName) + "\n" + mixingNote
    }
}
