import Foundation
import Observation

/// The commands the app brings, whose spoken phrases the user can edit.
enum BuiltinCommand: String, CaseIterable, Identifiable, Codable, Sendable {
    case send, clear, enter, escape, stop, ask

    var id: Self { self }

    /// What it does at the end of a phrase. "procesa" has none: it goes first (see `VoiceCommand.question`).
    var command: VoiceCommand? {
        switch self {
        case .ask: nil
        case .send: .send
        case .clear: .clear
        case .enter: .key(.enter)
        case .escape: .key(.escape)
        case .stop: .stop
        }
    }

    var name: String {
        switch self {
        case .send: String(localized: "Enviar")
        case .clear: String(localized: "Borrar")
        case .enter: String(localized: "Intro")
        case .escape: String(localized: "Escape")
        case .stop: String(localized: "Parar")
        case .ask: String(localized: "Procesar")
        }
    }

    var detail: String {
        switch self {
        case .send: String(localized: "Envía lo oído y sigue escuchando.")
        case .clear: String(localized: "Descarta lo oído y sigue escuchando.")
        case .enter: String(localized: "Envía lo oído y pulsa Intro.")
        case .escape: String(localized: "Envía lo oído y pulsa Escape.")
        case .stop: String(localized: "Envía lo oído y deja de escuchar.")
        case .ask: String(localized: "Al principio de la frase: el modelo de Pulir lo procesa y se envía solo su respuesta.")
        }
    }

    var symbol: String {
        switch self {
        case .send: "paperplane"
        case .clear: "trash"
        case .enter: "return"
        case .escape: "escape"
        case .stop: "stop.circle"
        case .ask: "sparkles"
        }
    }

    var defaultPhrases: [String] {
        switch self {
        case .send: ["enviar", "envía"]
        case .clear: ["borrar", "borra", "cancelar", "cancela"]
        case .enter: ["intro", "enter"]
        case .escape: ["escape"]
        case .ask: ["procesa", "procesar"]
        case .stop: ["parar", "terminar", "dejar de escuchar", "deja de escuchar", "parar de escuchar", "para de escuchar"]
        }
    }

    var englishPhrases: [String] {
        switch self {
        case .send: ["send"]
        case .clear: ["delete", "clear", "cancel"]
        case .enter: ["enter", "return"]
        case .escape: ["escape"]
        case .ask: ["process", "answer"]
        case .stop: ["stop", "finish", "stop listening"]
        }
    }
}

/// The phrases that trigger each built-in command. A command missing from the saved data keeps its defaults,
/// so a command added in a later version works without the user doing anything.
@Observable
final class VoiceCommandStore {
    static let shared = VoiceCommandStore()

    var phrases: [BuiltinCommand: [String]] { didSet { save() } }

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "voiceCommands") {
        self.defaults = defaults
        self.key = key
        let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([BuiltinCommand: [String]].self, from: $0) } ?? [:]
        phrases = Dictionary(uniqueKeysWithValues: BuiltinCommand.allCases.map { ($0, saved[$0] ?? $0.defaultPhrases) })
    }

    func reset() {
        phrases = Dictionary(uniqueKeysWithValues: BuiltinCommand.allCases.map { ($0, $0.defaultPhrases) })
    }

    func phrases(for language: SpeechLanguage) -> [BuiltinCommand: [String]] {
        guard language == .english || language == .auto else { return phrases }
        return Dictionary(uniqueKeysWithValues: BuiltinCommand.allCases.map { command in
            (command, (phrases[command] ?? []) + command.englishPhrases)
        })
    }

    private func save() {
        if let data = try? JSONEncoder().encode(phrases) { defaults.set(data, forKey: key) }
    }
}
