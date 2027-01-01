import Foundation
import Testing
@testable import VozKey

/// The chats of the Agentes: kept in their files, the last 1000 messages, news, deleting, and which
/// answers on a screen are new to a chat.
@MainActor
struct AgentChatTests {
    static func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "AgentChats-\(UUID().uuidString)") }

    static let pedro = HcTerminal(address: "piepi/t3", name: "pedro", state: "live", labels: [:], cwd: "/home/me/vozkey",
                                  status: HcStatus(state: "idle"))

    @Test func theTaskIsTheAgentsTitleWithoutItsMarkAndNotAPromptOrItsName() {
        #expect(HcTerminal.task(from: "✳ Arreglar los tests", name: "pedro") == "Arreglar los tests")
        #expect(HcTerminal.task(from: "⠂ Saludo y presentación", name: "pedro") == "Saludo y presentación")
        #expect(HcTerminal.task(from: "nieldm@occulus:~/Projects/vozkey", name: "pedro") == nil)
        #expect(HcTerminal.task(from: "✳ Pedro", name: "pedro") == nil)
        #expect(HcTerminal.task(from: " ✳ ", name: "pedro") == nil)
        var shell = Self.pedro
        shell.status = nil
        shell.title = "Arreglar los tests"
        #expect(shell.task == nil)
    }

    @Test func theChatKeepsTheLastTaskAcrossLaunchesAndAfterTheAgentFinished() throws {
        let folder = Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AgentChatStore(directory: folder)
        var pedro = Self.pedro
        pedro.title = "✳ Arreglar los tests"
        #expect(store.findOrCreate(for: pedro).task == "Arreglar los tests")
        pedro.title = "✳ Publicar la versión"
        store.keepTask(of: pedro)
        // A title that says nothing leaves the last task.
        pedro.title = "pedro"
        store.keepTask(of: pedro)

        let kept = try #require(AgentChatStore(directory: folder).chat(for: pedro))
        #expect(kept.task == "Publicar la versión")
        pedro.state = "finished"
        #expect(AgentChatList.Entry(chat: kept, terminal: nil).task == "Publicar la versión")
    }

    @Test func aChatIsKeptAcrossLaunches() throws {
        let folder = Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AgentChatStore(directory: folder)
        let chat = store.findOrCreate(for: Self.pedro)
        #expect(chat.machine == "piepi" && chat.folder == "/home/me/vozkey" && chat.name == "pedro")
        store.append(AgentChatMessage(kind: .call), to: chat.id)
        store.append(AgentChatMessage(kind: .user, text: "corre los tests"), to: chat.id)
        store.append(AgentChatMessage(kind: .agent, text: "Pasan.", detail: "Pasan los 40 tests."), to: chat.id)
        store.update(chat.id) {
            $0.sessionID = "abc"
            $0.mark = "Hola."
        }
        store.markSeen(chat.id)

        let again = AgentChatStore(directory: folder)
        let kept = try #require(again.chat(for: Self.pedro))
        #expect(kept == store.chat(id: chat.id))
        #expect(kept.messages.map(\.kind) == [.call, .user, .agent])
        #expect(kept.messages.last?.whole == "Pasan los 40 tests.")
        #expect(kept.sessionID == "abc" && kept.mark == "Hola.")
        #expect(again.count == 1 && again.messageCount == 2)
        #expect(again.byteSize > 0)
    }

    @Test func onlyTheLast1000MessagesAreKept() throws {
        let folder = Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AgentChatStore(directory: folder)
        let chat = store.findOrCreate(for: Self.pedro)
        for index in 0..<2100 { store.append(AgentChatMessage(kind: .agent, text: "\(index)"), to: chat.id) }
        #expect(store.chat(id: chat.id)?.messages.count == AgentChatStore.limit)
        #expect(store.chat(id: chat.id)?.messages.first?.text == "1100")
        let again = try #require(AgentChatStore(directory: folder).chat(id: chat.id))
        #expect(again.messages.count == AgentChatStore.limit)
        #expect(again.messages.first?.text == "1100" && again.messages.last?.text == "2099")
        // The file was rewritten on the way: it holds no more than twice what is kept.
        let lines = try String(contentsOf: folder.appending(path: chat.id.uuidString + ".jsonl"), encoding: .utf8)
            .split(separator: "\n").count
        #expect(lines <= 2 * AgentChatStore.limit + 10)
    }

    @Test func anAnswerNotSeenIsNews() {
        let store = AgentChatStore(directory: nil)
        let chat = store.findOrCreate(for: Self.pedro)
        store.append(AgentChatMessage(kind: .user, text: "hola"), to: chat.id)
        #expect(!store.hasNews(chat))
        store.append(AgentChatMessage(kind: .agent, text: "Hola."), to: chat.id)
        #expect(store.hasNews(chat))
        store.markSeen(chat.id)
        #expect(!store.hasNews(chat))
        store.append(AgentChatMessage(kind: .error, text: "Sin conexión"), to: chat.id)
        #expect(!store.hasNews(chat))
    }

    @Test func aChatIsDeletedOrEmptied() throws {
        let folder = Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AgentChatStore(directory: folder)
        let pedro = store.findOrCreate(for: Self.pedro)
        let other = store.findOrCreate(for: HcTerminal(address: "t1", state: "live", labels: [:]))
        store.update(pedro.id) { $0.sessionID = "abc" }
        store.append(AgentChatMessage(kind: .user, text: "hola"), to: pedro.id)
        store.clearMessages(pedro.id)
        #expect(store.chat(id: pedro.id)?.messages.isEmpty == true)
        #expect(AgentChatStore(directory: folder).chat(id: pedro.id)?.sessionID == "abc")
        store.delete(other.id)
        #expect(store.count == 1)
        store.deleteAll()
        #expect(store.count == 0 && store.byteSize == 0)
        #expect(AgentChatStore(directory: folder).chats.isEmpty)
    }

    /// The same address in another folder is another Agente: the core started again.
    @Test func aTerminalMapsToTheChatOfItsAddressAndFolder() {
        let store = AgentChatStore(directory: nil)
        let chat = store.findOrCreate(for: Self.pedro)
        #expect(store.findOrCreate(for: Self.pedro).id == chat.id)
        var renamed = Self.pedro
        renamed.labels["voz"] = "Pedrito"
        #expect(store.findOrCreate(for: renamed).name == "Pedrito")
        var elsewhere = Self.pedro
        elsewhere.cwd = "/home/me/otro"
        #expect(store.chat(for: elsewhere) == nil)
        #expect(store.findOrCreate(for: elsewhere).id != chat.id)
    }

    @Test func newAnswersAreTheOnesAfterTheMarkOrTheLastKept() {
        var chat = AgentChat(for: Self.pedro)
        let screen = ["Antes.", "Hola, soy Pedro.", "Miro los tests.", "Pasan todos."]
        // Never looked at: nothing on the screen is new.
        #expect(HcPlugin.newAnswers(screen, after: chat).isEmpty)
        chat.mark = ""
        #expect(HcPlugin.newAnswers(screen, after: chat) == screen)
        chat.mark = "Hola, soy Pedro."
        chat.messages = [AgentChatMessage(kind: .user, text: "corre los tests")]
        #expect(HcPlugin.newAnswers(screen, after: chat) == ["Miro los tests.", "Pasan todos."])
        chat.messages.append(AgentChatMessage(kind: .agent, text: "Miro los tests."))
        #expect(HcPlugin.newAnswers(screen, after: chat) == ["Pasan todos."])
        #expect(HcPlugin.newAnswers(screen, after: chat, heard: ["Pasan todos."]).isEmpty)
        // Read again while the screen redraws: the end differs, it is the same message.
        chat.messages.append(AgentChatMessage(kind: .agent, text: "Lo dejo así, los tests pasan"))
        #expect(HcPlugin.newAnswers(["Lo dejo así, los tests pasan todos."], after: chat).isEmpty)
        // The mark scrolled away: only the last one is surely new.
        chat.messages = [AgentChatMessage(kind: .user, text: "sigue")]
        #expect(HcPlugin.newAnswers(["Uno.", "Dos."], after: chat) == ["Dos."])
    }
}
