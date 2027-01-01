import Foundation
import Observation

/// One line of an Agente's chat: what the user said, what the Agente answered, an error, or the start of a Llamada.
struct AgentChatMessage: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case user, agent, error
        /// The separator at the start of a Llamada: «Llamada · 28 dic 10:15», from `date`.
        case call
    }
    var id = UUID()
    var kind: Kind
    /// What was read aloud: the answer, or its summary. Empty for `call`.
    var text = ""
    /// The whole answer when `text` is its summary.
    var detail: String?
    var date = Date()
    /// The photos and files sent with a `user` message.
    var attachments: [ChatAttachment]?

    /// The answer as the Agente wrote it.
    var whole: String { detail ?? text }
}

/// The chat of one Agente, kept on the phone across Llamadas. Keyed by its own id: a resumed
/// Agente gets a new terminal address and takes over the same chat.
struct AgentChat: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    /// The terminal it is in now: `t7`, `piepi/t3`.
    var address: String
    /// The machine it runs on, nil for the core.
    var machine: String?
    /// Where it runs: «/Users/nieldm/Projects/vozkey».
    var folder: String?
    /// How it is said aloud, as the terminal last gave it.
    var name: String
    /// What it works on, as its terminal last said it (`HcTerminal.task`): it stays once the Agente finished.
    var task: String?
    /// Claude Code's session id when VozKey made it, to resume it.
    var sessionID: String?
    var created = Date()
    var messages: [AgentChatMessage] = []
    /// When the chat was last open or in a Llamada.
    var lastSeen = Date.distantPast
    /// The last answer on its screen when the last message was sent to it, "" when there was none:
    /// the answers after it (or after one saved since) are new. nil: not known yet, so nothing on the screen is.
    var mark: String?

    /// The last message's date, else when it was made.
    var lastActivity: Date { messages.last?.date ?? created }
    /// Something besides Llamada separators.
    var hasMessages: Bool { messages.contains { $0.kind != .call } }
    /// The Agente said something not seen since the chat was last open or in a Llamada.
    var hasNews: Bool { messages.last { $0.kind == .agent }.map { $0.date > lastSeen } ?? false }

    init(for terminal: HcTerminal) {
        address = terminal.address
        machine = terminal.machine
        folder = terminal.cwd
        name = terminal.spokenName
        task = terminal.task
    }

    /// The live `terminal` is this Agente: it has its address, and its folder when both say one
    /// (a core that started again may give the address to another).
    func belongs(_ terminal: HcTerminal) -> Bool {
        terminal.address == address && (folder == nil || terminal.cwd == nil || folder == terminal.cwd)
    }
}

/// The chats of the Agentes, only on the phone (never in the `.vozkey` backup): one file of JSON
/// lines per chat in Application Support, with its last `limit` messages.
@Observable
final class AgentChatStore {
    static let shared = AgentChatStore(directory: .applicationSupportDirectory.appending(path: "AgentChats"))
    static let limit = 1000

    /// One line of a chat's file: its identity and state (the last one counts), or a message.
    private enum Record: Codable {
        case info(AgentChat)
        case message(AgentChatMessage)
    }

    /// Where the files are; nil keeps the chats in memory only.
    let directory: URL?
    private(set) var chats: [AgentChat] = []
    /// Lines in each chat's file; past twice the limit it is rewritten with only what is kept.
    @ObservationIgnored private var lines: [AgentChat.ID: Int] = [:]

    init(directory: URL?) {
        self.directory = directory
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "jsonl" {
            let records = AppendLog<Record>(url: file).records()
            var chat: AgentChat?
            var messages: [AgentChatMessage] = []
            for record in records {
                switch record {
                case .info(let info): chat = info
                case .message(let message): messages.append(message)
                }
            }
            guard var chat else { continue }
            chat.messages = Array(messages.suffix(Self.limit))
            chats.append(chat)
            lines[chat.id] = records.count
        }
        chats.sort { $0.created < $1.created }
    }

    func chat(id: AgentChat.ID) -> AgentChat? { chats.first { $0.id == id } }

    /// The chat of the Agente in `terminal`, if it has one: the newest that it belongs to.
    func chat(for terminal: HcTerminal) -> AgentChat? { chats.last { $0.belongs(terminal) } }

    /// Its chat, made now when it has none. Its name and task follow the terminal's.
    @discardableResult
    func findOrCreate(for terminal: HcTerminal) -> AgentChat {
        guard let chat = chat(for: terminal) else {
            let chat = AgentChat(for: terminal)
            chats.append(chat)
            write(chat)
            return chat
        }
        if chat.name != terminal.spokenName { update(chat.id) { $0.name = terminal.spokenName } }
        keepTask(of: terminal)
        return self.chat(id: chat.id) ?? chat
    }

    /// The task its terminal says now goes into its chat, if it has one; a terminal that says none leaves the last.
    func keepTask(of terminal: HcTerminal) {
        guard let task = terminal.task, let chat = chat(for: terminal), chat.task != task else { return }
        update(chat.id) { $0.task = task }
    }

    /// Changes a chat's identity or state (address, session id, mark…) and saves it. Not its messages.
    func update(_ id: AgentChat.ID, _ change: (inout AgentChat) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        let messages = chats[index].messages
        change(&chats[index])
        chats[index].messages = messages
        save(.info(info(chats[index])), to: id)
    }

    /// `terminal` is a new Agente's (`id` nil: a new chat) or the resumed one's of chat `id`: the chat
    /// takes its address, machine and folder, and any other chat that held that address lets it go.
    @discardableResult
    func claim(_ terminal: HcTerminal, for id: AgentChat.ID? = nil, _ change: (inout AgentChat) -> Void = { _ in }) -> AgentChat {
        for other in chats where other.id != id && other.belongs(terminal) { update(other.id) { $0.address = "" } }
        guard let id, chat(id: id) != nil else {
            var chat = AgentChat(for: terminal)
            change(&chat)
            chats.append(chat)
            write(chat)
            return chat
        }
        update(id) { chat in
            chat.address = terminal.address
            chat.machine = terminal.machine
            chat.folder = terminal.cwd ?? chat.folder
            change(&chat)
        }
        return chat(id: id) ?? AgentChat(for: terminal)
    }

    func append(_ message: AgentChatMessage, to id: AgentChat.ID) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        chats[index].messages.append(message)
        if chats[index].messages.count > Self.limit { chats[index].messages.removeFirst(chats[index].messages.count - Self.limit) }
        save(.message(message), to: id)
    }

    /// Open, or in a Llamada: what it holds is seen.
    func markSeen(_ id: AgentChat.ID) { update(id) { $0.lastSeen = Date() } }

    func hasNews(_ chat: AgentChat) -> Bool { self.chat(id: chat.id)?.hasNews ?? chat.hasNews }

    /// The chat is gone, with whatever it knew about the Agente (its session id too).
    func delete(_ id: AgentChat.ID) {
        chats.removeAll { $0.id == id }
        lines[id] = nil
        if let url = url(of: id) { try? FileManager.default.removeItem(at: url) }
    }

    /// Its messages are gone; who the Agente is (machine, folder, name, session id) stays.
    func clearMessages(_ id: AgentChat.ID) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        chats[index].messages = []
        chats[index].mark = nil
        write(chats[index])
    }

    /// «Borrar conversaciones»: every chat is gone.
    func deleteAll() {
        chats.map(\.id).forEach(delete)
    }

    /// For Almacenamiento: the chats, their messages and the bytes their files take.
    var count: Int { chats.count }
    var messageCount: Int { chats.reduce(0) { $0 + $1.messages.filter { $0.kind != .call }.count } }
    var byteSize: Int64 {
        chats.compactMap { url(of: $0.id) }.reduce(0) { total, url in
            total + Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
    }

    private func url(of id: AgentChat.ID) -> URL? { directory?.appending(path: id.uuidString + ".jsonl") }

    private func info(_ chat: AgentChat) -> AgentChat {
        var info = chat
        info.messages = []
        return info
    }

    private func save(_ record: Record, to id: AgentChat.ID) {
        guard let url = url(of: id) else { return }
        let count = lines[id, default: 0] + 1
        guard count <= 2 * Self.limit + 10 else { return write(chat(id: id)) }
        try? AppendLog<Record>(url: url).append(record)
        lines[id] = count
    }

    /// Rewrites the chat's file with only what it keeps.
    private func write(_ chat: AgentChat?) {
        guard let chat, let url = url(of: chat.id) else { return }
        let records = [Record.info(info(chat))] + chat.messages.map(Record.message)
        try? AppendLog<Record>(url: url).replace(with: records)
        lines[chat.id] = records.count
    }
}

extension CallLine {
    /// A message of the chat as the Llamada's screen shows it.
    init(_ message: AgentChatMessage) {
        self.init(id: message.id, fromUser: message.kind == .user, text: message.text, detail: message.detail,
                  callStarted: message.kind == .call ? message.date : nil, attachments: message.attachments ?? [])
    }
}

extension AgentChatMessage {
    /// A line of the Llamada as its chat keeps it; `error` when it says what failed.
    init(_ line: CallLine, error: Bool = false) {
        self.init(id: line.id, kind: line.callStarted != nil ? .call : line.fromUser ? .user : error ? .error : .agent,
                  text: line.text, detail: line.detail, date: line.callStarted ?? Date(),
                  attachments: line.attachments.isEmpty ? nil : line.attachments)
    }
}
