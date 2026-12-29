import Foundation
import Testing
@testable import VozKey

/// Resuming a finished Agente made by VozKey: `claude --resume` in a new terminal that takes over its chat,
/// from «Llamar» in the chat or «llamar a <nombre>»; the others stay read only.
@MainActor
struct HcResumeTests {
    static let session = "0b5c4d1e-8a8f-4c43-9a57-3f1f6f0d2a11"

    /// The chat of Lucía, who finished in t7 on `machine` in vozkey, with what she said; made by VozKey when `session`.
    static func finished(_ chats: AgentChatStore, name: String = "Lucía", session: String? = session,
                         machine: String? = nil) -> AgentChat {
        let address = machine.map { $0 + "/t7" } ?? "t7"
        let chat = chats.claim(HcTerminal(address: address, state: "finished", labels: ["voz": name], cwd: "/Users/me/vozkey")) {
            $0.sessionID = session
            $0.mark = "Listo."
        }
        chats.append(AgentChatMessage(kind: .user, text: "revisa el login"), to: chat.id)
        chats.append(AgentChatMessage(kind: .agent, text: "Listo."), to: chat.id)
        return chats.chat(id: chat.id) ?? chat
    }

    @Test func callingAFinishedOneResumesItInTheSameChat() async throws {
        let core = FakeHcCore()
        let chats = AgentChatStore(directory: nil)
        let chat = Self.finished(chats)
        let (plugin, registry, _) = await HcChatTests.connected(core, chats: chats)
        #expect(plugin.canCall(chat) && !plugin.isResuming(chat))

        let calling = Task { await plugin.call(chat) }
        await HcChatTests.until { !core.runs.isEmpty }
        let run = try #require(core.runs.first)
        let argv = run["argv"] as? [String] ?? []
        #expect(Array(argv.prefix(5)) == ["/bin/zsh", "-l", "-c", #"exec claude "$@""#, "zsh"])
        #expect(Array(argv.dropFirst(5).prefix(3)) == ["--resume", Self.session, "--append-system-prompt"])
        #expect(argv.last?.hasPrefix("Te llamas Lucía.") == true && argv.count == 9)
        #expect(run["cwd"] as? String == "/Users/me/vozkey" && run["on"] == nil && run["name"] as? String == "lucia")
        #expect((run["labels"] as? [String: String]) == ["voz": "Lucía", "origen": "vozkey"])

        // Started, not yet reporting its status: «Retomando…», and it already holds the chat.
        await HcChatTests.until { plugin.terminals.contains { $0.address == "t40" } }
        #expect(plugin.isResuming(chat) && !plugin.canCall(chat))
        let resumed = try #require(plugin.terminals.first { $0.address == "t40" })
        #expect(plugin.chat(of: resumed)?.id == chat.id)
        #expect(chats.chat(id: chat.id)?.mark == nil)

        core.status("t40", "idle")
        #expect(await calling.value)
        #expect(!plugin.isResuming(chat))
        #expect(plugin.call?.title == "Lucía" && plugin.callTerminal == "t40")
        #expect(chats.chat(id: chat.id)?.messages.map(\.kind) == [.user, .agent, .call])
        #expect(chats.count == 1 && chats.chat(id: chat.id)?.sessionID == Self.session)
        plugin.hangUp()
        withExtendedLifetime(registry) {}
    }

    @Test func aMachineThatIsGoneIsSaidAndKeptInTheChat() async throws {
        let core = FakeHcCore()
        core.runError = "machine_unknown"
        let chats = AgentChatStore(directory: nil)
        let chat = Self.finished(chats, machine: "piepi")
        let (plugin, registry, heard) = await HcChatTests.connected(core, chats: chats)

        #expect(await plugin.call(chat) == false)
        let said = HcError.rpc(kind: "machine_unknown", message: "x").localizedDescription
        #expect(core.runs.first?["on"] as? String == "piepi")
        #expect((core.runs.first?["argv"] as? [String])?.first == "/bin/sh")
        #expect(!plugin.isResuming(chat) && plugin.call == nil)
        #expect(chats.chat(id: chat.id)?.messages.last.map { [$0.kind == .error, $0.text == said] } == [true, true])
        #expect(heard.spoken == [said])
        // It can be tried again.
        #expect(plugin.canCall(chat))
        withExtendedLifetime(registry) {}
    }

    @Test func aResumedOneThatClosesAtOnceIsAnError() async throws {
        let core = FakeHcCore()
        let chats = AgentChatStore(directory: nil)
        let chat = Self.finished(chats)
        let (plugin, registry, heard) = await HcChatTests.connected(core, chats: chats)

        let calling = Task { await plugin.call(chat) }
        await HcChatTests.until { plugin.terminals.contains { $0.address == "t40" } }
        core.event("t40", "finished")
        #expect(await calling.value == false)
        let said = HcError.notResumed("Lucía").localizedDescription
        #expect(chats.chat(id: chat.id)?.messages.last?.text == said && heard.spoken == [said])
        #expect(!plugin.isResuming(chat) && plugin.call == nil)
        withExtendedLifetime(registry) {}
    }

    @Test func llamarAFindsAFinishedOneWhenNoLiveOneHasTheName() async throws {
        let core = FakeHcCore()
        let chats = AgentChatStore(directory: nil)
        let old = Self.finished(chats)
        let chat = Self.finished(chats)
        chats.update(old.id) { $0.address = "t3" }
        let (plugin, registry, _) = await HcChatTests.connected(core, chats: chats)
        #expect(plugin.canCall(named: "lucia") && !plugin.canCall(named: "Marta"))

        let calling = Task { await plugin.startCall(named: "Lucía") }
        await HcChatTests.until { plugin.terminals.contains { $0.address == "t40" } }
        // The one active last of the two.
        #expect(plugin.isResuming(chat) && !plugin.isResuming(old))
        core.status("t40", "idle")
        #expect(await calling.value)
        #expect(plugin.callTerminal == "t40")
        plugin.hangUp()
        withExtendedLifetime(registry) {}
    }

    @Test func aLiveOneWithTheNameWins() async throws {
        let core = FakeHcCore()
        core.terminals.append(#"{"address":"t20","state":"live","cwd":"/Users/me/web","labels":{"voz":"Lucía"},"status":{"state":"idle"}}"#)
        let chats = AgentChatStore(directory: nil)
        _ = Self.finished(chats)
        let (plugin, registry, _) = await HcChatTests.connected(core, chats: chats)

        #expect(plugin.canCall(named: "Lucía"))
        #expect(await plugin.startCall(named: "Lucía"))
        #expect(plugin.callTerminal == "t20" && core.runs.isEmpty)
        plugin.hangUp()
        withExtendedLifetime(registry) {}
    }

    @Test func oneNotMadeByVozKeyIsReadOnly() async throws {
        let core = FakeHcCore()
        let chats = AgentChatStore(directory: nil)
        let chat = Self.finished(chats, name: "Pedro", session: nil)
        let (plugin, registry, _) = await HcChatTests.connected(core, chats: chats)

        #expect(!plugin.canCall(chat) && !plugin.canCall(named: "Pedro"))
        #expect(await plugin.call(chat) == false)
        #expect(await plugin.startCall(named: "Pedro") == false)
        #expect(core.runs.isEmpty && plugin.call == nil)
        // Made by VozKey but hc is off: not either.
        let offline = HcPlugin(chats: chats) { _, _ in FakeLineStream() }
        #expect(!offline.canCall(Self.finished(chats)))
        withExtendedLifetime(registry) {}
    }
}
