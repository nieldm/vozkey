import Foundation
import Observation

/// Every dictation, saved before it is sent, so an error never loses it, and every Comando de voz once it ran.
struct HistoryEntry: Codable, Hashable, Identifiable, Sendable {
    /// `copied`: there was no board, so the text went to the clipboard.
    enum State: String, Codable, Sendable { case pending, sent, failed, copied }
    var id = UUID()
    var date = Date()
    /// The dictated text, or the words that said the command.
    var text: String
    var state: State = .pending
    var error: String?
    /// Set when the entry is a Comando de voz.
    var command: VoiceCommand?
    /// The target of a «dile a», when it was not the active one.
    var target: UInt8?
    /// What a «VozKey borrar» discarded, to copy or send it later. nil in entries saved before #60.
    var cleared: String?
    /// Something the Ayudante did with a Herramienta. nil in entries saved before #70.
    var ayudante: Bool?
}

/// Kept on the phone only, in a file of its own that each change appends to. Newest first.
@Observable
final class HistoryStore {
    static let shared = HistoryStore(file: .applicationSupportDirectory.appending(path: "History.jsonl"),
                                     migratingFrom: UserDefaultsStorage.app)
    static let limit = 200
    /// Where the history was kept before it had a file; read once, when there is no file yet.
    static let legacyKey = StorageKey("VozKeyHistory", default: [HistoryEntry]())

    /// One change: an entry added or changed, or one removed.
    private enum Change: Codable {
        case put(HistoryEntry)
        case delete(UUID)
    }

    private let log: AppendLog<Change>
    /// Lines in the file; past twice the limit it is rewritten with only the current entries.
    private var lines = 0

    private(set) var items: [HistoryEntry]

    init(file: URL, migratingFrom legacy: (any SettingsStorage)? = nil) {
        log = AppendLog(url: file)
        items = []
        if !log.exists, let old = legacy?[Self.legacyKey], !old.isEmpty {
            items = Array(old.prefix(Self.limit))
            compact()
            return
        }
        let changes = log.records()
        changes.forEach(apply)
        lines = changes.count
    }

    @discardableResult
    func record(_ text: String) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let entry = HistoryEntry(text: trimmed)
        save(.put(entry))
        return entry.id
    }

    /// A Comando de voz that already ran: sent, or failed with `error`.
    func record(_ command: VoiceCommand, target: UInt8? = nil, error: String? = nil, cleared: String? = nil) {
        let cleared = cleared?.trimmingCharacters(in: .whitespacesAndNewlines)
        save(.put(HistoryEntry(text: command.phrase(), state: error == nil ? .sent : .failed,
                               error: error, command: command, target: target, cleared: cleared?.isEmpty == false ? cleared : nil)))
    }

    /// A step of the Ayudante that already ran: done, or failed with `error`.
    func record(step: String, error: String?) {
        save(.put(HistoryEntry(text: step, state: error == nil ? .sent : .failed, error: error, ayudante: true)))
    }

    func mark(_ id: UUID?, sent: Bool, error: String? = nil) {
        mark(id, sent ? .sent : .failed, error: error)
    }

    func mark(_ id: UUID?, _ state: HistoryEntry.State, error: String? = nil) {
        guard var entry = items.first(where: { $0.id == id }) else { return }
        entry.state = state
        entry.error = error
        save(.put(entry))
    }

    func delete(_ id: UUID) { save(.delete(id)) }

    func clear() {
        items = []
        compact()
    }

    private func apply(_ change: Change) {
        switch change {
        case .put(let entry):
            if let i = items.firstIndex(where: { $0.id == entry.id }) {
                items[i] = entry
            } else {
                items = Array(([entry] + items).prefix(Self.limit))
            }
        case .delete(let id):
            items.removeAll { $0.id == id }
        }
    }

    private func save(_ change: Change) {
        apply(change)
        lines += 1
        if lines > 2 * Self.limit { return compact() }
        try? log.append(change)
    }

    /// Rewrites the file with the current entries, oldest first so that reading it back puts the newest first.
    private func compact() {
        try? log.replace(with: items.reversed().map(Change.put))
        lines = items.count
    }
}
