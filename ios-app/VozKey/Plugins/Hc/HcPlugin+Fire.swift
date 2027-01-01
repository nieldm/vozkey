import Foundation

/// What a call whose answer says nothing needed decodes to.
struct HcIgnored: Decodable {}

extension HcPlugin {
    /// «Despedir»: the Agente's program ends (`terminal.kill`), its terminal goes (`terminal.rm`), and its chat
    /// is deleted with whatever it knew (the session id too, so it cannot be resumed). False, with everything kept,
    /// when hc could not end a live Agente.
    @discardableResult
    func fire(_ entry: AgentChatList.Entry) async -> Bool {
        if let address = entry.terminal?.address ?? entry.chat?.address, !address.isEmpty {
            // Hung up first: its end is no news to say in the Llamada.
            if address == callTerminal { hangUp() }
            if entry.terminal != nil {
                do {
                    _ = try await client().call("terminal.kill", HcParams.Terminal(terminal: address), as: HcIgnored.self)
                } catch HcError.rpc(kind: "not_found", _) {
                } catch {
                    return false
                }
            }
            // Finished now or long ago; hc may have removed it already.
            _ = try? await client().call("terminal.rm", HcParams.Terminal(terminal: address), as: HcIgnored.self)
            unfollow(address)
            terminals.removeAll { $0.address == address }
        }
        if let chat = entry.chat {
            resuming.remove(chat.id)
            chats.delete(chat.id)
        }
        return true
    }
}
