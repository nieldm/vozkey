import Foundation

/// What a row of «Llamadas» opens: a chat, or a live Agente that has none yet (it gets one on the first
/// Llamada or message, not by being listed).
enum AgentChatRef: Hashable {
    case chat(AgentChat.ID)
    case terminal(String)
}

/// The «Llamadas» list: «Conversaciones» (chats with messages, live or finished, the last activity first) and
/// «Sin llamar» (live Agentes with no messages, the newest first), and the words of each row.
enum AgentChatList {
    /// A row: its chat, its live terminal, or both.
    struct Entry: Identifiable {
        var chat: AgentChat?
        var terminal: HcTerminal?
        var id: AgentChatRef { chat.map { .chat($0.id) } ?? .terminal(terminal?.address ?? "") }
        var name: String { terminal?.spokenName ?? chat?.name ?? "" }
        var machine: String? { terminal?.machine ?? chat?.machine }
        var folder: String? { terminal?.cwd ?? chat?.folder }
        /// What it works on: as its terminal says it now, else as its chat kept it.
        var task: String? { terminal?.task ?? chat?.task }
        /// The terminal's status, «finished» when it has none live.
        var state: String { terminal.map { $0.status?.state ?? "" } ?? "finished" }
        /// The state in words, «terminado» once its terminal is gone; nil for a program that says none.
        var stateWord: String? {
            let state = terminal == nil ? "done" : state
            return state.isEmpty ? nil : HcSpeech.shownState(state)
        }
        /// Blocked or failed: its dot is orange.
        var needsYou: Bool { ["blocked", "error"].contains(state) }
        var hasNews: Bool { chat?.hasNews ?? false }
        /// The last thing said, else the start of its last Llamada.
        var preview: AgentChatMessage? { chat?.messages.last { $0.kind != .call } ?? chat?.messages.last }
        /// Its last activity; for an Agente with no chat, unknown (hc does not say when a terminal started).
        var date: Date? { chat?.lastActivity }
    }

    static func sections(chats: [AgentChat], terminals: [HcTerminal]) -> (conversations: [Entry], uncalled: [Entry]) {
        let live = terminals.filter { $0.state == "live" }
        // A live terminal is the newest chat's that it belongs to, as `AgentChatStore.chat(for:)` says.
        let chatOf: (HcTerminal) -> AgentChat? = { terminal in chats.last { $0.belongs(terminal) } }
        let entries = chats.map { chat in Entry(chat: chat, terminal: live.first { chatOf($0)?.id == chat.id }) }
        let conversations = entries.filter { !($0.chat?.messages.isEmpty ?? true) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        // hc lists terminals in the order they were made, so the last is the newest.
        let uncalled = live.filter(\.isAgent).reversed().compactMap { terminal -> Entry? in
            let chat = chatOf(terminal)
            return chat?.messages.isEmpty ?? true ? Entry(chat: chat, terminal: terminal) : nil
        }
        return (conversations, uncalled)
    }

    /// Where it runs: «occulus · ~/Projects/vozkey», the core's name when `machine` is nil.
    static func place(machine: String?, folder: String?, core: String) -> String {
        [machine ?? core, folder.map { shortFolder($0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The home folder as `~`; past `limit` characters, cut at the start at a `/`, so the project shows:
    /// «…/clientes/vozkey».
    static func shortFolder(_ path: String, limit: Int = 32) -> String {
        var path = path
        if let home = path.range(of: #"^(/Users/[^/]+|/home/[^/]+|/root)(?=/|$)"#, options: .regularExpression) {
            path.replaceSubrange(home, with: "~")
        }
        guard path.count > limit else { return path }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        var kept: [Substring] = []
        for part in parts.reversed() {
            guard kept.isEmpty || kept.joined(separator: "/").count + part.count + 3 <= limit else { break }
            kept.insert(part, at: 0)
        }
        return "…/" + kept.joined(separator: "/")
    }

    /// The time since `date`, as on Twitter: «ahora», «5 min», «2 h», «3 d», and after a week the day
    /// («21 dic»; with the year when it was another). `locale` says the language.
    static func ago(_ date: Date, now: Date = Date(), locale: Locale = .current, calendar: Calendar = .current) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        let minutes = seconds / 60, hours = minutes / 60, days = hours / 24
        func word(_ resource: LocalizedStringResource) -> String {
            var resource = resource
            resource.locale = locale
            return String(localized: resource)
        }
        switch seconds {
        case ..<60: return word("ahora")
        case ..<3600: return word("\(minutes) min")
        case ..<86_400: return word("\(hours) h")
        case ..<(7 * 86_400): return word("\(days) d")
        default:
            let style = calendar.isDate(date, equalTo: now, toGranularity: .year)
                ? Date.FormatStyle.dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year()
            return date.formatted(style.locale(locale)).replacingOccurrences(of: ".", with: "")
        }
    }
}

extension HcPlugin {
    /// The «Llamadas» list now.
    var chatList: (conversations: [AgentChatList.Entry], uncalled: [AgentChatList.Entry]) {
        AgentChatList.sections(chats: chats.chats, terminals: terminals)
    }

    /// The row of `ref`, if it is still there: a chat, or a live Agente that has one now or none yet.
    func entry(_ ref: AgentChatRef) -> AgentChatList.Entry? {
        switch ref {
        case .chat(let id):
            guard let chat = chats.chat(id: id) else { return nil }
            return AgentChatList.Entry(chat: chat, terminal: terminal(of: chat))
        case .terminal(let address):
            guard let terminal = terminals.first(where: { $0.address == address && $0.state == "live" }) else { return nil }
            return AgentChatList.Entry(chat: chat(of: terminal), terminal: terminal)
        }
    }

    /// The chat of a row, made now for a live Agente with none: for its first Llamada or message.
    func chatForUse(_ entry: AgentChatList.Entry) -> AgentChat? {
        entry.chat ?? entry.terminal.map { chats.findOrCreate(for: $0) }
    }

    /// Deleting a row: a live Agente keeps who it is (back to «Sin llamar»), a finished one goes.
    func forget(_ chat: AgentChat) {
        if terminal(of: chat) != nil { chats.clearMessages(chat.id) } else { chats.delete(chat.id) }
    }

    /// «Borrar conversaciones»: every row deleted that way.
    func forgetAll() { chats.chats.forEach(forget) }
}
