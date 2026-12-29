import Foundation
import Observation

/// The chat with VozKey: its Llamadas, each after a separator, and what is written to it. Only on the phone
/// (never in the `.vozkey` backup), one file of JSON lines with its last `AgentChatStore.limit` messages.
/// It is only shown: the Ayudante still answers with the last minutes alone (`AyudanteMemory`).
@Observable
final class AyudanteChatStore {
    static let shared = AyudanteChatStore(file: .applicationSupportDirectory.appending(path: "AyudanteChat.jsonl"))
    static var limit: Int { AgentChatStore.limit }

    /// One line of the file: a message, or when the chat was last seen (the last one counts).
    private enum Record: Codable {
        case message(AgentChatMessage)
        case seen(Date)
    }

    /// Where it is kept; nil keeps it in memory only.
    let file: URL?
    private(set) var messages: [AgentChatMessage] = []
    /// When it was last open or in a Llamada.
    private(set) var lastSeen = Date.distantPast
    /// Lines in the file; past twice the limit it is rewritten with only what is kept.
    @ObservationIgnored private var lines = 0

    init(file: URL?) {
        self.file = file
        guard let file else { return }
        let records = AppendLog<Record>(url: file).records()
        for record in records {
            switch record {
            case .message(let message): messages.append(message)
            case .seen(let date): lastSeen = date
            }
        }
        messages = Array(messages.suffix(Self.limit))
        lines = records.count
    }

    /// Something besides Llamada separators.
    var hasMessages: Bool { messages.contains { $0.kind != .call } }
    /// VozKey answered something not seen since the chat was last open or in a Llamada.
    var hasNews: Bool { messages.last { $0.kind == .agent }.map { $0.date > lastSeen } ?? false }
    /// The last thing said, else the start of its last Llamada.
    var preview: AgentChatMessage? { messages.last { $0.kind != .call } ?? messages.last }
    var lastActivity: Date? { messages.last?.date }

    func append(_ message: AgentChatMessage) {
        messages.append(message)
        if messages.count > Self.limit { messages.removeFirst(messages.count - Self.limit) }
        save(.message(message))
    }

    /// Open, or in a Llamada: what it holds is seen.
    func markSeen() {
        lastSeen = Date()
        save(.seen(lastSeen))
    }

    /// A swipe or «Borrar conversaciones»: its messages are gone, the row stays.
    func clear() {
        messages = []
        write()
    }

    /// For Almacenamiento: the messages and the bytes its file takes.
    var messageCount: Int { messages.filter { $0.kind != .call }.count }
    var byteSize: Int64 {
        guard let file else { return 0 }
        return Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
    }

    private func save(_ record: Record) {
        guard let file else { return }
        guard lines + 1 <= 2 * Self.limit + 10 else { return write() }
        try? AppendLog<Record>(url: file).append(record)
        lines += 1
    }

    /// Rewrites the file with only what it keeps.
    private func write() {
        guard let file else { return }
        let records = messages.map(Record.message) + [.seen(lastSeen)]
        try? AppendLog<Record>(url: file).replace(with: records)
        lines = records.count
    }
}
