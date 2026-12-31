import Foundation

/// An Agente whose answers go to its chat: after a message, in a Llamada or not, and while the app is active.
struct HcFollow {
    var chat: AgentChat.ID
    /// It works on the last message: its screen is read every few seconds.
    var waiting = false
    /// Something was added since the last message.
    var answered = false
    /// The answers added (or being added) since the last message, so none is added twice meanwhile.
    var heard: Set<String> = []
    var poll: Task<Void, Never>?
}

/// The chats of the Agentes: what is said to them and what they answer, kept across Llamadas. Outside a
/// Llamada their answers go to the chat silently: when they stop working, on the way while they work after
/// a message, and when the app comes back to the foreground.
extension HcPlugin {
    /// The live terminal of the Agente of `chat`.
    func terminal(of chat: AgentChat) -> HcTerminal? {
        terminals.first { $0.state == "live" && chat.belongs($0) && chats.chat(for: $0)?.id == chat.id }
    }

    /// The chat of the Agente in `terminal`, if it has one.
    func chat(of terminal: HcTerminal) -> AgentChat? { chats.chat(for: terminal) }

    /// Its Agente waits for an answer or failed: the chat's dot is orange.
    func needsYou(_ chat: AgentChat) -> Bool {
        ["blocked", "error"].contains(terminal(of: chat)?.status?.state ?? "")
    }

    /// Writes to the Agente of `chat` without calling: kept in the chat, and its answers come there.
    /// In its Llamada, it is said in the Llamada. False when it has no live terminal or the text did not go.
    @discardableResult
    func send(_ text: String, files: [ChatFile] = [], to chat: AgentChat) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !files.isEmpty, let terminal = terminal(of: chat) else { return false }
        chats.markSeen(chat.id)
        do {
            let attachments = try await put(files, beside: terminal.address)
            if terminal.address == callTerminal, call != nil {
                await say(Self.message(text, with: attachments))
                return true
            }
            try await write(text, to: terminal.address, attachments: attachments)
            return true
        } catch {
            return false
        }
    }

    /// Each file goes beside the terminal at `address`, in order; the first that fails stops the rest.
    func put(_ files: [ChatFile], beside address: String) async throws -> [ChatAttachment] {
        var attachments: [ChatAttachment] = []
        for file in files {
            let put: HcPut = try await client().call("terminal.put", HcParams.Put(terminal: address, name: file.name,
                                                                                  data: file.data.base64EncodedString()))
            attachments.append(ChatAttachment(name: file.name, path: put.path, thumbnail: file.thumbnail))
        }
        return attachments
    }

    /// What the Agente gets: the text, then the path of each attachment, which it opens to read.
    static func message(_ text: String, with attachments: [ChatAttachment]) -> String {
        ([text] + attachments.map(\.path)).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Sends `text` to the terminal at `address` and keeps it in its Agente's chat, then follows its
    /// answers there. A failure is kept too, and thrown. The paths of `attachments` go after the text; the chat
    /// keeps the text and shows the attachments.
    func write(_ text: String, to address: String, attachments: [ChatAttachment] = []) async throws {
        let sent = Self.message(text, with: attachments)
        guard let terminal = terminals.first(where: { $0.address == address }) else {
            let _: HcSent = try await client().call("terminal.send", HcParams.Send(terminal: address, text: sent))
            return
        }
        let chat = chats.findOrCreate(for: terminal)
        // What is on its screen was said before: the last message's reads stop and the screen is marked before
        // this one is kept, so no read in between takes an old answer for a new one.
        follows[address]?.poll?.cancel()
        follows[address, default: HcFollow(chat: chat.id)].chat = chat.id
        await markScreen(address)
        chats.append(AgentChatMessage(kind: .user, text: text, attachments: attachments.isEmpty ? nil : attachments), to: chat.id)
        expect(address, chat: chat.id)
        do {
            let _: HcSent = try await client().call("terminal.send", HcParams.Send(terminal: address, text: sent))
            pollWhileWorking(address)
        } catch {
            follows[address]?.waiting = false
            chats.append(AgentChatMessage(kind: .error, text: error.localizedDescription), to: chat.id)
            throw error
        }
    }

    /// A message is going to the Agente at `address`: its answers are followed into `chat`.
    func expect(_ address: String, chat: AgentChat.ID) {
        follows[address, default: HcFollow(chat: chat)].chat = chat
        follows[address]?.waiting = true
        follows[address]?.answered = false
        follows[address]?.heard = []
    }

    /// What its screen shows now came before the message: its last answer is the chat's mark.
    func markScreen(_ address: String) async {
        guard let chat = follows[address]?.chat,
              let screen: HcRead = try? await client().call("terminal.read", HcParams.Read(terminal: address, lines: Self.readLines))
        else { return }
        let mark = HcSpeech.answers(screen.text, limit: Self.showLimit).last ?? ""
        chats.update(chat) { $0.mark = mark }
    }

    /// Every few seconds while the Agente works on a message, adds the answers it finished on the way: each one
    /// that something follows, a tool call or the working line, since the last may still be growing.
    func pollWhileWorking(_ address: String) {
        follows[address]?.poll?.cancel()
        follows[address]?.poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard let self, !Task.isCancelled, self.follows[address]?.waiting == true else { return }
                await self.addNewAnswers(address, final: false)
            }
        }
    }

    /// It answered: no more reading while it works.
    func stopWaiting(_ address: String) {
        follows[address]?.waiting = false
        follows[address]?.poll?.cancel()
        follows[address]?.poll = nil
    }

    /// Its terminal is gone.
    func unfollow(_ address: String) {
        stopWaiting(address)
        follows[address] = nil
    }

    func stopFollowing() { follows.keys.forEach(unfollow) }

    /// Adds the answers on the screen at `address` that its chat does not have; in its Llamada they are
    /// read aloud too, summarized when long. `final`: it stopped working, so the last one is whole too.
    /// False when there was none.
    @discardableResult
    func addNewAnswers(_ address: String, final: Bool) async -> Bool {
        guard follows[address] != nil,
              let result: HcRead = try? await client().call("terminal.read", HcParams.Read(terminal: address, lines: Self.readLines)),
              let id = follows[address]?.chat, let chat = chats.chat(id: id) else { return false }
        guard chat.mark != nil else {
            // The first look at its screen: what is there was said before the chat.
            chats.update(id) { $0.mark = HcSpeech.answers(result.text, limit: Self.showLimit).last ?? "" }
            return false
        }
        let answers = final ? HcSpeech.answers(result.text, limit: Self.showLimit)
            : HcSpeech.finishedAnswers(result.text, limit: Self.showLimit)
        let new = Self.newAnswers(answers, after: chat, heard: follows[address]?.heard ?? [])
        for answer in new {
            follows[address]?.heard.insert(answer)
            follows[address]?.answered = true
            guard callTerminal == address, call != nil else {
                chats.append(AgentChatMessage(kind: .agent, text: answer), to: id)
                continue
            }
            let line = await spoken(answer)
            chats.append(AgentChatMessage(line), to: id)
            guard callTerminal == address else { continue }
            chats.markSeen(id)
            call?.lines.append(line)
            await context?.reply(HcSpeech.speakable(String(line.text.prefix(Self.detailLimit))), voice: callVoice)
        }
        return !new.isEmpty
    }

    /// The answers on a screen, in order, that came after what `chat` has: after the last one that is its
    /// mark or an answer it kept since its last message (or one in `heard`), and that it does not have.
    /// Its mark gone from the screen, only the last one.
    static func newAnswers(_ answers: [String], after chat: AgentChat, heard: Set<String> = []) -> [String] {
        guard let mark = chat.mark else { return [] }
        let saved = chat.messages.reversed().prefix { $0.kind != .user }.filter { $0.kind == .agent }.map(\.whole) + heard
        let known = (mark.isEmpty ? [] : [mark]) + saved
        let rest: ArraySlice<String>
        if let last = answers.lastIndex(where: { answer in known.contains { sameMessage(answer, $0) } }) {
            rest = answers[(last + 1)...]
        } else {
            rest = mark.isEmpty ? answers[...] : answers.suffix(1)
        }
        return rest.filter { answer in !saved.contains { sameMessage(answer, $0) } }
    }

    /// An Agente with a chat, outside its Llamada, stopped working: done, blocked or failed, or idle after
    /// working. What it said goes to its chat, silently.
    func chatStatusChanged(_ address: String, from old: String?) async {
        guard let terminal = terminals.first(where: { $0.address == address }), let chat = chats.chat(for: terminal) else { return }
        let state = terminal.status?.state ?? ""
        guard state != old, Self.answered(state, after: old) else { return }
        follows[address, default: HcFollow(chat: chat.id)].chat = chat.id
        stopWaiting(address)
        await addNewAnswers(address, final: true)
    }

    /// What a notification shows of an answer: Notification Center cuts it shorter still.
    static let noticeLimit = 300

    /// What the Agente in `terminal` answered to the last message in its chat, if it has.
    func lastAnswer(of terminal: HcTerminal) -> String? {
        guard let last = chats.chat(for: terminal)?.messages.last, last.kind == .agent else { return nil }
        return String(last.text.prefix(Self.noticeLimit))
    }

    /// The Agente answered: done, blocked or failed, or back to idle after working (some Agentes never say done).
    static func answered(_ state: String, after old: String?) -> Bool {
        ["done", "blocked", "error"].contains(state) || (state == "idle" && old == "working")
    }

    /// Back in the foreground (the events reconnected): each live Agente with a chat gets what it said
    /// meanwhile, the last answer too unless it still works. The Llamada's answers are read as when it answers.
    func catchUp() async {
        for terminal in terminals where terminal.state == "live" {
            guard let chat = chats.chat(for: terminal) else { continue }
            let address = terminal.address
            let working = terminal.status?.state == "working"
            if address == callTerminal, call != nil {
                if call?.waiting == true, !working { await callStatusChanged(from: "working") }
                continue
            }
            follows[address, default: HcFollow(chat: chat.id)].chat = chat.id
            if !working { stopWaiting(address) }
            await addNewAnswers(address, final: !working)
        }
    }
}
