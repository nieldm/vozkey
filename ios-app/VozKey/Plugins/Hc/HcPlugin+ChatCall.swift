import Foundation

/// «Llamar» from a chat: a live Agente is called; a finished one is resumed first (see `docs/chats-de-agentes.md`, 7).
extension HcPlugin {
    /// How long a resumed Agente has to report its status before the Llamada starts anyway.
    static let resumeWait: Duration = .seconds(15)

    /// Whether «Llamar» works for this chat now: its Agente is live, or finished, made by VozKey and hc is on.
    func canCall(_ chat: AgentChat) -> Bool { terminal(of: chat) != nil || canResume(chat) }

    /// The chat is being resumed: its screen says «Retomando…».
    func isResuming(_ chat: AgentChat) -> Bool { resuming.contains(chat.id) }

    /// Calls the chat's Agente, resuming it first when it finished; false when it cannot be called or did not resume.
    @discardableResult
    func call(_ chat: AgentChat) async -> Bool {
        if let terminal = terminal(of: chat) {
            await startCall(terminal.address)
            return true
        }
        guard canResume(chat) else { return false }
        return await resume(chat)
    }

    /// Finished, with the session id VozKey gave it, not resuming already, and hc connected.
    func canResume(_ chat: AgentChat) -> Bool {
        guard chat.sessionID != nil, !resuming.contains(chat.id), terminal(of: chat) == nil,
              case .connected = phase else { return false }
        return true
    }

    /// The finished Agente whose name `spoken` is, made by VozKey: the one active last when several were.
    func resumable(named spoken: String) -> AgentChat? {
        let key = HcSpeech.fold(spoken)
        return chats.chats.filter { HcSpeech.fold($0.name) == key && canResume($0) }.max { $0.lastActivity < $1.lastActivity }
    }

    /// `claude --resume` in a new terminal on its machine and folder, with its name and instructions: it takes
    /// over the chat, and once it reports its status the Llamada starts there. A failure goes to the chat and is said.
    private func resume(_ chat: AgentChat) async -> Bool {
        guard let session = chat.sessionID else { return false }
        resuming.insert(chat.id)
        context?.show(english ? "Resuming \(chat.name)…" : "Retomando a \(chat.name)…")
        do {
            let terminal = try await runResumed(chat, session: session)
            try await waitStarted(terminal, name: chat.name)
            resuming.remove(chat.id)
            await startCall(terminal.address)
            return true
        } catch {
            resuming.remove(chat.id)
            let reason = HcProblem.from(error).reason
            chats.append(AgentChatMessage(kind: .error, text: reason), to: chat.id)
            await answer(reason)
            return false
        }
    }

    /// Runs it under its own name; one that hc still holds gets a number («lucia-2»), the voice name stays.
    private func runResumed(_ chat: AgentChat, session: String) async throws -> HcTerminal {
        let arguments = ["--resume", session, "--append-system-prompt", agentInstructions(chat.name)]
        let slug = HcNewAgent.slug(chat.name)
        for name in [slug] + (2...5).map({ "\(slug)-\($0)" }) {
            let params = HcParams.Run(argv: Self.claudeArgv(arguments, on: chat.machine), on: chat.machine, cwd: chat.folder,
                                      name: name, labels: ["voz": chat.name, "origen": "vozkey"])
            do {
                let terminal: HcTerminal = try await client().call("terminal.run", params)
                if !terminals.contains(where: { $0.address == terminal.address }) { terminals.append(terminal) }
                // What its screen shows again is from before: the first look marks it.
                chats.claim(terminal, for: chat.id) { $0.mark = nil }
                return terminal
            } catch HcError.rpc(kind: "name_taken", _) {
                continue
            }
        }
        throw HcError.rpc(kind: "name_taken", message: "")
    }

    /// Waits until `claude` reports its status, at most `resumeWait`; it closing meanwhile (its conversation
    /// gone) is an error. The events keep `terminals` current, so nothing polls.
    private func waitStarted(_ terminal: HcTerminal, name: String) async throws {
        let address = terminal.address
        _ = try await waitUntil(deadline: .now + Self.resumeWait) {
            guard let now = terminals.first(where: { $0.address == address }) else { return true }
            return now.state != "live" || now.status != nil
        }
        guard terminals.first(where: { $0.address == address })?.state == "live" else { throw HcError.notResumed(name) }
    }
}
