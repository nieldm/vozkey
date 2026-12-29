import Foundation
import Testing
@testable import VozKey

/// «Llamadas»: which Agentes go in «Conversaciones» and «Sin llamar» and in what order, where each runs,
/// and the time since its last activity.
@MainActor
struct AgentChatListTests {
    static func agent(_ address: String, _ name: String, state: String = "live", status: String? = "idle") -> HcTerminal {
        HcTerminal(address: address, name: name, state: state, labels: [:], cwd: "/Users/me/Projects/\(name)",
                   status: status.map { HcStatus(state: $0) })
    }

    static func chat(_ terminal: HcTerminal, said: [(AgentChatMessage.Kind, TimeInterval)] = []) -> AgentChat {
        var chat = AgentChat(for: terminal)
        chat.created = Date(timeIntervalSince1970: 0)
        chat.messages = said.map { AgentChatMessage(kind: $0.0, text: "hola", date: Date(timeIntervalSince1970: $0.1)) }
        return chat
    }

    @Test func conversationsGoByLastActivityAndUncalledNewestFirst() {
        let ana = Self.agent("t1", "ana"), beto = Self.agent("t2", "beto"), carla = Self.agent("t3", "carla")
        let dani = Self.agent("t4", "dani"), shell = Self.agent("t5", "zsh", status: nil)
        let gone = Self.agent("t9", "eva", state: "finished")
        let chats = [
            Self.chat(ana, said: [(.user, 10), (.agent, 20)]),
            Self.chat(gone, said: [(.call, 30), (.user, 40)]),
            // Its messages cleared: back to «Sin llamar».
            Self.chat(beto),
        ]
        let list = AgentChatList.sections(chats: chats, terminals: [ana, beto, carla, dani, shell, gone])
        #expect(list.conversations.map(\.name) == ["eva", "ana"])
        #expect(list.conversations.map(\.state) == ["finished", "idle"])
        #expect(list.conversations[0].stateWord == "terminado")
        #expect(list.uncalled.map(\.name) == ["dani", "carla", "beto"])
        #expect(list.uncalled[2].chat != nil && list.uncalled[0].chat == nil)
        #expect(list.uncalled[0].id == .terminal("t4"))
    }

    @Test func aNewerChatTakesTheTerminalOverAndTheOldOneIsFinished() {
        let ana = Self.agent("t1", "ana")
        var old = Self.chat(ana, said: [(.user, 10)])
        old.created = Date(timeIntervalSince1970: 0)
        var new = Self.chat(ana, said: [(.user, 50)])
        new.created = Date(timeIntervalSince1970: 1)
        let list = AgentChatList.sections(chats: [old, new], terminals: [ana])
        #expect(list.conversations.map(\.chat?.id) == [new.id, old.id])
        #expect(list.conversations.map { $0.terminal != nil } == [true, false])
        #expect(list.uncalled.isEmpty)
    }

    @Test func theNewsAndTheOrangeDot() {
        var chat = Self.chat(Self.agent("t1", "ana"), said: [(.agent, 20)])
        let blocked = Self.agent("t1", "ana", status: "blocked")
        #expect(AgentChatList.sections(chats: [chat], terminals: [blocked]).conversations[0].needsYou)
        #expect(AgentChatList.sections(chats: [chat], terminals: []).conversations[0].hasNews)
        chat.lastSeen = Date(timeIntervalSince1970: 30)
        let seen = AgentChatList.sections(chats: [chat], terminals: [Self.agent("t1", "ana")]).conversations[0]
        #expect(!seen.hasNews && !seen.needsYou)
    }

    @Test func thePreviewIsTheLastThingSaid() {
        let chat = Self.chat(Self.agent("t1", "ana"), said: [(.agent, 20), (.call, 30)])
        let entry = AgentChatList.sections(chats: [chat], terminals: []).conversations[0]
        #expect(entry.preview?.kind == .agent)
        #expect(entry.date == Date(timeIntervalSince1970: 30))
    }

    @Test func thePlaceShortensTheHomeAndKeepsTheProject() {
        #expect(AgentChatList.place(machine: nil, folder: "/Users/nieldm/Projects/vozkey", core: "occulus") == "occulus · ~/Projects/vozkey")
        #expect(AgentChatList.place(machine: "piepi", folder: "/home/pi/bot", core: "occulus") == "piepi · ~/bot")
        #expect(AgentChatList.place(machine: "piepi", folder: nil, core: "occulus") == "piepi")
        #expect(AgentChatList.shortFolder("/Users/nieldm") == "~")
        #expect(AgentChatList.shortFolder("/Users/nieldm/a") == "~/a")
        #expect(AgentChatList.shortFolder("/Usersx/a") == "/Usersx/a")
        #expect(AgentChatList.shortFolder("/opt/tools") == "/opt/tools")
        let long = AgentChatList.shortFolder("/Users/nieldm/Projects/clientes/acme/apps/ios-vozkey")
        #expect(long == "…/clientes/acme/apps/ios-vozkey")
        #expect(long.count <= 32)
        #expect(AgentChatList.shortFolder("/x/" + String(repeating: "a", count: 40)) == "…/" + String(repeating: "a", count: 40))
    }

    @Test func theTimeSinceIsShortAsOnTwitter() throws {
        let es = Locale(identifier: "es_ES")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Madrid"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12)))
        func ago(_ seconds: TimeInterval, _ locale: Locale = es) -> String {
            AgentChatList.ago(now.addingTimeInterval(-seconds), now: now, locale: locale, calendar: calendar)
        }
        #expect(ago(0) == "ahora")
        #expect(ago(59) == "ahora")
        #expect(ago(-30) == "ahora")
        #expect(ago(5 * 60) == "5 min")
        #expect(ago(2 * 3600 + 59 * 60) == "2 h")
        #expect(ago(3 * 86_400) == "3 d")
        #expect(ago(7 * 86_400) == "21 dic")
        #expect(ago(400 * 86_400).hasSuffix("2025"))
        let en = Locale(identifier: "en_US")
        #expect(ago(10, en) == "now")
        #expect(ago(5 * 60, en) == "5m")
        #expect(ago(2 * 3600, en) == "2h")
        #expect(ago(3 * 86_400, en) == "3d")
        #expect(ago(7 * 86_400, en) == "Dec 21")
    }
}
