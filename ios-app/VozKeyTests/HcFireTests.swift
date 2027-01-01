import Foundation
import Testing
@testable import VozKey

/// «Despedir»: the Agente's program ends, its terminal goes and its chat is deleted; a failure keeps everything.
@MainActor
struct HcFireTests {
    @Test func firingALiveAgenteKillsItRemovesItsTerminalAndDeletesItsChat() async throws {
        let core = FakeHcCore()
        let (plugin, registry, _) = await HcChatTests.connected(core)
        let chat = plugin.chats.findOrCreate(for: plugin.terminals[0])
        #expect(await plugin.send("mira los logs", to: chat))
        let entry = try #require(plugin.entry(.chat(chat.id)))

        #expect(await plugin.fire(entry))
        #expect(core.calls.filter { $0.hasPrefix("terminal.kill") || $0.hasPrefix("terminal.rm") }
                == ["terminal.kill t12", "terminal.rm t12"])
        #expect(plugin.chats.chat(id: chat.id) == nil)
        #expect(!plugin.terminals.contains { $0.address == "t12" })
        #expect(plugin.chatList.conversations.isEmpty && plugin.chatList.uncalled.isEmpty)
        withExtendedLifetime(registry) {}
    }

    @Test func firingAnAgenteNeverCalledNeedsNoChat() async throws {
        let core = FakeHcCore()
        let (plugin, registry, _) = await HcChatTests.connected(core)
        let entry = try #require(plugin.entry(.terminal("t12")))

        #expect(await plugin.fire(entry))
        #expect(core.calls.contains("terminal.kill t12"))
        #expect(plugin.terminals.isEmpty && plugin.chats.chats.isEmpty)
        withExtendedLifetime(registry) {}
    }

    @Test func firingAFinishedAgenteOnlyRemovesWhatIsLeft() async throws {
        let core = FakeHcCore()
        let (plugin, registry, _) = await HcChatTests.connected(core)
        var chat = plugin.chats.findOrCreate(for: plugin.terminals[0])
        plugin.chats.update(chat.id) { $0.address = "t99" }
        chat = try #require(plugin.chats.chat(id: chat.id))
        let entry = try #require(plugin.entry(.chat(chat.id)))
        #expect(entry.terminal == nil)

        #expect(await plugin.fire(entry))
        #expect(!core.calls.contains { $0.hasPrefix("terminal.kill") })
        #expect(core.calls.contains("terminal.rm t99"))
        #expect(plugin.chats.chat(id: chat.id) == nil)
        #expect(plugin.terminals.map(\.address) == ["t12"])
        withExtendedLifetime(registry) {}
    }

    @Test func aKillThatFailsKeepsTheAgenteAndItsChat() async throws {
        let core = FakeHcCore()
        core.errors["terminal.kill"] = "unavailable"
        let (plugin, registry, _) = await HcChatTests.connected(core)
        let chat = plugin.chats.findOrCreate(for: plugin.terminals[0])
        let entry = try #require(plugin.entry(.chat(chat.id)))

        #expect(await plugin.fire(entry) == false)
        #expect(!core.calls.contains { $0.hasPrefix("terminal.rm") })
        #expect(plugin.chats.chat(id: chat.id) != nil)
        #expect(plugin.terminals.map(\.address) == ["t12"])
        withExtendedLifetime(registry) {}
    }

    @Test func firingTheCalledAgenteHangsUpFirst() async throws {
        let core = FakeHcCore()
        let (plugin, registry, heard) = await HcChatTests.connected(core)
        await plugin.startCall("t12")
        #expect(plugin.call != nil)
        let entry = try #require(plugin.entry(.terminal("t12")))

        #expect(await plugin.fire(entry))
        #expect(plugin.call == nil)
        core.event("t12", "finished")
        await HcChatTests.until { false }
        #expect(heard.replies.isEmpty)
        withExtendedLifetime(registry) {}
    }
}
