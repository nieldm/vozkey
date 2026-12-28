import Foundation
import Testing
@testable import VozKey

struct AyudanteCallTests {
    /// A Llamada whose answers are «eco: …», each read at once; written, «escrito: …», never read.
    final class Line {
        let call: AyudanteCall
        var asked: [String] = [], said: [String] = []
        var hold = false

        init(chat: AyudanteChatStore = AyudanteChatStore(file: nil)) {
            call = AyudanteCall(ayudante: Ayudante(model: ScriptedToolModel([])), chat: chat)
            call.answer = { [unowned self] text in
                asked.append(text)
                while hold { try? await Task.sleep(for: .milliseconds(5)); if Task.isCancelled { break } }
                return "eco: \(text)"
            }
            call.answerQuietly = { [unowned self] text in
                asked.append(text)
                return "escrito: \(text)"
            }
            call.reply = { [unowned self] in said.append($0) }
        }

        func settle(_ done: () -> Bool) async {
            for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
        }
    }

    @Test func talksWithoutTheName() async {
        let line = Line()
        line.call.start()
        await line.call.say("abre Safari")
        await line.call.say("VozKey, y ahora Notas")
        await line.settle { line.said.count == 2 }
        #expect(line.asked == ["abre Safari", "y ahora Notas"])
        #expect(line.said == ["eco: abre Safari", "eco: y ahora Notas"])
        #expect(line.call.call?.lines.filter(\.fromUser).count == 2)
        #expect(line.call.call?.waiting == false)
    }

    @Test func nothingIsAskedWithoutALlamada() async {
        let line = Line()
        await line.call.say("abre Safari")
        #expect(line.asked.isEmpty)
    }

    @Test func anAnswerAfterHangingUpIsNotSaid() async {
        let line = Line()
        line.hold = true
        line.call.start()
        await line.call.say("abre Safari")
        await line.settle { line.asked.count == 1 }
        line.call.hangUp()
        line.hold = false
        try? await Task.sleep(for: .milliseconds(50))
        #expect(line.said.isEmpty)
        #expect(line.call.call == nil)
        #expect(line.call.ayudante.pending == nil)
        // The next Llamada works and continues the chat, without the answer that came too late.
        line.call.start()
        #expect(line.call.call?.lines.map(\.text) == ["", "abre Safari", ""])
        await line.call.say("hola")
        await line.settle { !line.said.isEmpty }
        #expect(line.said == ["eco: hola"])
    }

    @Test func theLlamadaRemembersPastTwoMinutes() {
        var memory = AyudanteMemory()
        let start = Date.now
        memory.held = true
        memory.add("abre Notas", "Hecho", steps: [], now: start)
        #expect(memory.question("ciérralo", now: start + 600).contains("abre Notas"))
        memory.held = false
        #expect(memory.question("ciérralo", now: start + 600) == "ciérralo")
    }

    @Test func theRegistryGivesTheAppsLlamada() {
        let registry = PluginRegistry(plugins: [], store: PluginStore(storage: InMemoryStorage()), storage: InMemoryStorage(),
                                      secrets: { _ in InMemorySecretStore() })
        let call = AyudanteCall(ayudante: Ayudante(model: ScriptedToolModel([])), chat: AyudanteChatStore(file: nil))
        registry.appCall = call
        #expect(registry.activeCall == nil)
        call.start()
        #expect(registry.activeCall === call)
        call.hangUp()
        #expect(registry.activeCall == nil)
    }

    static func file() -> URL { FileManager.default.temporaryDirectory.appending(path: "AyudanteChat-\(UUID().uuidString).jsonl") }

    @Test func theChatIsKeptAcrossLlamadasWithASeparatorEach() async throws {
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file) }
        let line = Line(chat: AyudanteChatStore(file: file))
        line.call.start()
        await line.call.say("abre Safari")
        await line.settle { line.said.count == 1 }
        line.call.hangUp()

        // The app starts again: the next Llamada opens with the whole chat, then its own separator.
        let again = Line(chat: AyudanteChatStore(file: file))
        again.call.start()
        let lines = try #require(again.call.call?.lines)
        #expect(lines.map(\.text) == ["", "abre Safari", "eco: abre Safari", ""])
        #expect(lines.filter { $0.callStarted != nil }.count == 2)
        #expect(again.call.chat.messages.map(\.kind) == [.call, .user, .agent, .call])
        await again.call.say("y ahora Notas")
        await again.settle { again.said.count == 1 }
        #expect(AyudanteChatStore(file: file).messages.map(\.text).suffix(2) == ["y ahora Notas", "eco: y ahora Notas"])
        // Seen in the Llamada: no news.
        #expect(!again.call.chat.hasNews)
    }

    @Test func theSavedChatIsNotInTheAyudantesMemory() {
        let chat = AyudanteChatStore(file: nil)
        for index in 0..<30 {
            chat.append(AgentChatMessage(kind: .user, text: "pregunta \(index)"))
            chat.append(AgentChatMessage(kind: .agent, text: "respuesta \(index)"))
        }
        let line = Line(chat: chat)
        line.call.start()
        #expect(line.call.call?.lines.count == 61)
        // The model sees only what this Llamada says: the history is to read.
        #expect(line.call.ayudante.memory.question("hola") == "hola")
    }

    @Test func aWrittenMessageIsAnsweredInTheChatWithoutAWord() async {
        let line = Line()
        #expect(await line.call.write("VozKey, abre Safari"))
        #expect(line.asked == ["abre Safari"])
        #expect(line.said.isEmpty)
        #expect(line.call.call == nil && !line.call.thinking)
        #expect(line.call.chat.messages.map(\.kind) == [.user, .agent])
        #expect(line.call.chat.messages.last?.text == "escrito: abre Safari")
        // Answered after it was last seen: news until it is open again.
        #expect(line.call.chat.hasNews)
        line.call.chat.markSeen()
        #expect(!line.call.chat.hasNews)
        #expect(await !line.call.write("  "))
    }

    @Test func aWrittenYesRunsTheProposedCommand() async {
        let line = Line()
        var ran = 0
        line.call.runProposal = { ran += 1 }
        line.call.ayudante.show(AyudanteProposal(answer: "Di «intro».", command: .key(.enter), title: "Intro"))
        #expect(await line.call.write("sí"))
        #expect(ran == 1 && line.asked.isEmpty)
        line.call.ayudante.show(AyudanteProposal(answer: "Di «intro».", command: .key(.enter), title: "Intro"))
        #expect(await line.call.write("no"))
        #expect(ran == 1 && line.call.ayudante.pending == nil)
        #expect(line.call.chat.messages.map(\.text) == ["sí", "no"])
    }

    @Test func clearingEmptiesTheChatForGood() throws {
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file) }
        let chat = AyudanteChatStore(file: file)
        chat.append(AgentChatMessage(kind: .call))
        chat.append(AgentChatMessage(kind: .user, text: "hola"))
        chat.append(AgentChatMessage(kind: .agent, text: "Hola."))
        #expect(chat.messageCount == 2 && chat.hasMessages && chat.hasNews)
        #expect(chat.byteSize > 0)
        chat.clear()
        #expect(chat.messages.isEmpty && !chat.hasNews && chat.preview == nil)
        let again = AyudanteChatStore(file: file)
        #expect(again.messages.isEmpty && again.lastActivity == nil)
    }

    @Test func onlyTheLast1000MessagesAreKept() throws {
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file) }
        let chat = AyudanteChatStore(file: file)
        for index in 0..<2100 { chat.append(AgentChatMessage(kind: .agent, text: "\(index)")) }
        #expect(chat.messages.count == AyudanteChatStore.limit)
        let again = AyudanteChatStore(file: file)
        #expect(again.messages.first?.text == "1100" && again.messages.last?.text == "2099")
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").count
        #expect(lines <= 2 * AyudanteChatStore.limit + 10)
    }
}
