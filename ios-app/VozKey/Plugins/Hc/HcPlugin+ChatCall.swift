import Foundation

/// «Llamar» from a chat: a live Agente is called; a finished one is resumed first (see `docs/chats-de-agentes.md`, 7).
extension HcPlugin {
    /// Whether «Llamar» works for this chat now.
    func canCall(_ chat: AgentChat) -> Bool { terminal(of: chat) != nil }

    /// The chat is being resumed: its screen says «Retomando…».
    func isResuming(_ chat: AgentChat) -> Bool { false }

    /// Calls the chat's Agente; false when it cannot be called.
    @discardableResult
    func call(_ chat: AgentChat) async -> Bool {
        guard let terminal = terminal(of: chat) else { return false }
        await startCall(terminal.address)
        return true
    }
}
