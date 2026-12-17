import Foundation
import Observation

/// Every dictation, saved before it is sent, so an error never loses it.
struct HistoryEntry: Codable, Hashable, Identifiable, Sendable {
    enum State: String, Codable, Sendable { case pending, sent, failed }
    var id = UUID()
    var date = Date()
    var text: String
    var state: State = .pending
    var error: String?
}

/// Kept on the phone only, as JSON in UserDefaults. Newest first.
@Observable
final class HistoryStore {
    static let shared = HistoryStore()
    static let limit = 200
    private let key: String
    private let defaults: UserDefaults

    private(set) var items: [HistoryEntry] {
        didSet {
            if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: key) }
        }
    }

    init(defaults: UserDefaults = .standard, key: String = "VozKeyHistory") {
        self.defaults = defaults
        self.key = key
        let data = defaults.data(forKey: key)
        items = data.flatMap { try? JSONDecoder().decode([HistoryEntry].self, from: $0) } ?? []
    }

    @discardableResult
    func record(_ text: String) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let entry = HistoryEntry(text: trimmed)
        items = Array(([entry] + items).prefix(Self.limit))
        return entry.id
    }

    func mark(_ id: UUID?, sent: Bool, error: String? = nil) {
        guard let id, let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].state = sent ? .sent : .failed
        items[i].error = error
    }

    func delete(_ id: UUID) { items.removeAll { $0.id == id } }
    func clear() { items = [] }
}
