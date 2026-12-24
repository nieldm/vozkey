import Foundation
import Observation
import os

/// One finalized phrase and what became of it: the data to see which commands are missed or
/// run by mistake (#66).
struct CommandCandidate: Codable, Equatable, Identifiable, Sendable {
    enum Outcome: Codable, Equatable, Sendable {
        /// Ran these commands, by their words.
        case ran([String])
        /// Opened a Llamada.
        case call
        /// Ended in a command but had more before it, with no pause: written as text.
        case noPause([String])
        /// Plain dictation.
        case text
    }

    var id = UUID()
    var date = Date()
    /// What the speech model wrote, before the vocabulary correction; nil when it is `text`.
    var heard: String?
    var text: String
    /// How long the phrase was, for Parakeet and Whisper.
    var seconds: Double?
    var outcome: Outcome

    /// One line for sharing: «19:02 · 0,8 s · publicar → publicar».
    var line: String {
        let time = date.formatted(date: .omitted, time: .standard)
        let length = seconds.map { String(format: "%.1f s", $0) }
        let said = heard.map { "\($0) ⇢ \(text)" } ?? text
        return ([time, length, said].compactMap { $0 } + [outcome.word]).joined(separator: " · ")
    }
}

extension CommandCandidate.Outcome {
    var word: String {
        switch self {
        case .ran(let phrases): "comando: " + phrases.joined(separator: ", ")
        case .call: "llamada"
        case .noPause(let phrases): "sin pausa: " + phrases.joined(separator: ", ")
        case .text: "texto"
        }
    }
}

/// The last finalized phrases with their outcome, kept on the phone, also sent to `os.Logger`
/// (category «commands») for Console.app.
@MainActor @Observable
final class CommandLog {
    static let shared = CommandLog()
    static let limit = 300

    private static let entriesKey = StorageKey("commandLog.entries", default: [CommandCandidate]())
    private static let enabledKey = StorageKey("commandLog.enabled", default: true)
    private static let logger = Logger(subsystem: "com.nieldm.vozkey", category: "commands")

    /// Newest first.
    private(set) var entries: [CommandCandidate]
    var enabled: Bool { didSet { storage[Self.enabledKey] = enabled } }
    private let storage: any SettingsStorage

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        entries = storage[Self.entriesKey]
        enabled = storage[Self.enabledKey]
    }

    func record(_ candidate: CommandCandidate) {
        guard enabled else { return }
        Self.logger.debug("\(candidate.line, privacy: .private)")
        entries.insert(candidate, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        storage[Self.entriesKey] = entries
    }

    func clear() {
        entries = []
        storage[Self.entriesKey] = entries
    }

    /// Every entry, oldest first, one per line.
    var export: String { entries.reversed().map(\.line).joined(separator: "\n") }
}
