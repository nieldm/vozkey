import Foundation
import Testing
@testable import VozKey

/// A fake herdr-core: a screen per terminal that a test changes, status events it pushes, and every line sent.
@MainActor
final class FakeHcCore {
    var screens: [String: String] = [:]
    var terminals = [#"{"address":"t12","state":"live","cwd":"/Users/me/vozkey","labels":{"where":"vozkey / tab 2"},"status":{"state":"idle"}}"#]
    /// What `terminal.run` gives: the new terminal, or the error of kind `runError`.
    var run = #"{"address":"t40","state":"live","name":"lucia","cwd":"/Users/me/vozkey","labels":{"voz":"Lucía"}}"#
    var runError: String?
    /// Methods that answer with an error of the given kind: `["terminal.kill": "unavailable"]`.
    var errors: [String: String] = [:]
    private(set) var streams: [FakeLineStream] = []
    var sent: [String] { streams.flatMap(\.sent) }
    /// The texts `terminal.send` got, in order.
    var texts: [String] {
        sent.map(FakeLineStream.request).filter { $0.method == "terminal.send" }.compactMap { $0.params["text"] as? String }
    }
    /// The params of each `terminal.put`.
    var puts: [[String: Any]] { sent.map(FakeLineStream.request).filter { $0.method == "terminal.put" }.map(\.params) }
    /// Each call's method and terminal, in order: `terminal.kill t12`.
    var calls: [String] {
        sent.map(FakeLineStream.request).map { "\($0.method) \($0.params["terminal"] as? String ?? "")" }
    }
    /// The params of each `terminal.run`.
    var runs: [[String: Any]] { sent.map(FakeLineStream.request).filter { $0.method == "terminal.run" }.map(\.params) }

    func connect() -> FakeLineStream {
        let stream = FakeLineStream()
        stream.reply = { [unowned self] line in
            let request = FakeLineStream.request(line)
            if let kind = request.method == "terminal.run" ? runError : errors[request.method] {
                return [#"{"jsonrpc":"2.0","id":\#(request.id),"error":{"code":-32000,"message":"x","data":{"kind":"\#(kind)"}}}"#]
            }
            let result = switch request.method {
            case "hello": #"{"generation":1,"version":"0.1.23","core":{"id":"x","name":"occulus"}}"#
            case "terminal.run": run
            case "events.subscribe": #"{"seq":1,"terminals":[\#(terminals.joined(separator: ","))]}"#
            case "terminal.list": #"{"terminals":[\#(terminals.joined(separator: ","))],"machines":[]}"#
            case "terminal.send": #"{"turn":4,"status":"working"}"#
            case "terminal.put": #"{"path":"/tmp/hc-put/\#(request.params["name"] as? String ?? "")","bytes":3}"#
            case "terminal.read":
                String(data: (try? JSONEncoder().encode(["text": screens[request.params["terminal"] as? String ?? ""] ?? ""])) ?? Data(),
                       encoding: .utf8) ?? "{}"
            default: "{}"
            }
            return [#"{"jsonrpc":"2.0","id":\#(request.id),"result":\#(result)}"#]
        }
        streams.append(stream)
        return stream
    }

    /// A status event on the events connection.
    func status(_ terminal: String, _ state: String) {
        event(terminal, "status", data: #"{"status":{"state":"\#(state)"}}"#)
    }

    /// An event of `type` on the events connection: finished, labels…
    func event(_ terminal: String, _ type: String, data: String = "{}") {
        streams.first?.push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":2,"terminal":"\#(terminal)","type":"\#(type)","data":\#(data)}}"#)
    }
}

/// What the plugin said: read in a Llamada, spoken outside one, shown.
@MainActor
final class HcHeard {
    var replies: [String] = []
    var spoken: [String] = []
    var shown: [String] = []
}

/// Every Llamada continues the Agente's chat; outside it its answers go there silently: after hanging up,
/// after writing without calling or a «dile a», and when the app comes back to the foreground.
@MainActor
struct HcChatTests {
    /// Waits for `done`, a bounded number of turns.
    static func until(_ done: () -> Bool) async {
        for _ in 0..<20_000 where !done() { await Task.yield() }
    }

    static func connected(_ core: FakeHcCore, chats: AgentChatStore = AgentChatStore(directory: nil))
        async -> (HcPlugin, PluginRegistry, HcHeard) {
        let heard = HcHeard()
        let plugin = HcPlugin(chats: chats) { _, _ in core.connect() }
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.outputs = PluginOutputs(speak: { text, _, _ in heard.spoken.append(text) }, show: { heard.shown.append($0) },
                                         locale: { Locale(identifier: "es_ES") }, reply: { text, _ in heard.replies.append(text) })
        registry.setActive(plugin.id, true)
        plugin.host = "mac.local"
        plugin.user = "me"
        plugin.listen()
        await until { !plugin.terminals.isEmpty }
        return (plugin, registry, heard)
    }

    static func agentTexts(_ plugin: HcPlugin, _ address: String = "t12") -> [String] {
        guard let terminal = plugin.terminals.first(where: { $0.address == address }) else { return [] }
        return plugin.chat(of: terminal)?.messages.filter { $0.kind == .agent }.map(\.whole) ?? []
    }

    @Test func aNewTitleOfTheAgentGoesIntoItsChatAsItsTask() async throws {
        let core = FakeHcCore()
        let (plugin, registry, _) = await Self.connected(core)
        let chat = plugin.chats.findOrCreate(for: plugin.terminals[0])
        #expect(chat.task == nil)

        core.event("t12", "title", data: #"{"title":"✳ Descripción de la tarea"}"#)
        await Self.until { plugin.chats.chat(id: chat.id)?.task != nil }
        #expect(plugin.chats.chat(id: chat.id)?.task == "Descripción de la tarea")
        #expect(plugin.entry(.chat(chat.id))?.task == "Descripción de la tarea")
        withExtendedLifetime(registry) {}
    }

    @Test func aCallStartsWithTheHistoryAndASeparatorAndKeepsEveryLine() async throws {
        let core = FakeHcCore()
        core.screens["t12"] = "⏺ Hola, soy Pedro."
        let (plugin, registry, heard) = await Self.connected(core)

        await plugin.startCall("t12")
        await plugin.say("corre los tests")
        core.screens["t12"] = "⏺ Hola, soy Pedro.\n\n⏺ Pasan los 40."
        core.status("t12", "working")
        core.status("t12", "done")
        await Self.until { heard.replies.count == 1 }
        #expect(heard.replies == ["Pasan los 40."])
        plugin.hangUp()

        await plugin.startCall("t12")
        let lines = try #require(plugin.call?.lines)
        #expect(lines.map(\.text) == ["", "corre los tests", "Pasan los 40.", ""])
        #expect(lines.map { $0.callStarted != nil } == [true, false, false, true])
        let chat = try #require(plugin.chat(of: plugin.terminals[0]))
        #expect(chat.messages.map(\.kind) == [.call, .user, .agent, .call])
        #expect(chat.messages.map(\.id) == lines.map(\.id))
        #expect(!chat.hasNews)
        plugin.hangUp()
        withExtendedLifetime(registry) {}
    }

    @Test func afterHangingUpItsAnswersGoToTheChatSilently() async throws {
        let core = FakeHcCore()
        core.screens["t12"] = "⏺ Viejo."
        let (plugin, registry, heard) = await Self.connected(core)
        await plugin.startCall("t12")
        await plugin.say("revisa el login")
        plugin.hangUp()

        core.screens["t12"] = "⏺ Viejo.\n\n⏺ Arreglado: el token duraba poco."
        core.status("t12", "working")
        core.status("t12", "idle")
        await Self.until { Self.agentTexts(plugin) == ["Arreglado: el token duraba poco."] }
        #expect(Self.agentTexts(plugin) == ["Arreglado: el token duraba poco."])
        #expect(heard.replies.isEmpty && heard.spoken.isEmpty)
        let chat = try #require(plugin.chat(of: plugin.terminals[0]))
        #expect(chat.hasNews)

        // Read again (a poll, the foreground): nothing twice.
        await plugin.addNewAnswers("t12", final: true)
        await plugin.catchUp()
        #expect(Self.agentTexts(plugin) == ["Arreglado: el token duraba poco."])
        withExtendedLifetime(registry) {}
    }

    @Test func theForegroundCatchesUpAfterTheLastMessageOnly() async throws {
        let core = FakeHcCore()
        core.terminals.append(#"{"address":"t13","state":"live","cwd":"/Users/me/web","labels":{"where":"web / 1"},"status":{"state":"working"}}"#)
        core.screens["t12"] = "⏺ Antes de todo.\n\n⏺ Hola, soy Pedro.\n\n⏺ Uno.\n\n⏺ Dos."
        core.screens["t13"] = "⏺ Lo de siempre.\n\n⏺ Bash(ls)\n\n⏺ Escribiendo"
        let chats = AgentChatStore(directory: nil)
        let pedro = chats.findOrCreate(for: HcTerminal(address: "t12", state: "live", labels: [:], cwd: "/Users/me/vozkey"))
        chats.append(AgentChatMessage(kind: .user, text: "cuenta"), to: pedro.id)
        chats.update(pedro.id) { $0.mark = "Hola, soy Pedro." }
        // Never looked at: what its screen shows is from before the chat.
        let web = chats.findOrCreate(for: HcTerminal(address: "t13", state: "live", labels: [:], cwd: "/Users/me/web"))

        let (plugin, registry, heard) = await Self.connected(core, chats: chats)
        await Self.until { Self.agentTexts(plugin) == ["Uno.", "Dos."] && chats.chat(id: web.id)?.mark != nil }
        #expect(Self.agentTexts(plugin) == ["Uno.", "Dos."])
        #expect(chats.chat(id: web.id)?.messages.isEmpty == true)
        #expect(chats.chat(id: web.id)?.mark == "Escribiendo")

        // It works: only what something follows is finished.
        core.screens["t13"] = "⏺ Lo de siempre.\n\n⏺ Escribiendo\n\n⏺ Bash(ls)\n\n⏺ Ya casi"
        await plugin.catchUp()
        #expect(Self.agentTexts(plugin, "t13").isEmpty)
        core.screens["t13"] = "⏺ Escribiendo los tests ahora mismo\n\n⏺ Bash(ls)\n\n⏺ Ya casi\n\n⏺ Bash(make)"
        chats.update(web.id) { $0.mark = "Escribiendo los tests ahora" }
        await plugin.catchUp()
        #expect(Self.agentTexts(plugin, "t13") == ["Ya casi"])
        #expect(heard.replies.isEmpty)
        withExtendedLifetime(registry) {}
    }

    @Test func writingWithoutCallingSendsKeepsAndFollows() async throws {
        let core = FakeHcCore()
        core.screens["t12"] = "⏺ Listo para lo que quieras."
        let (plugin, registry, heard) = await Self.connected(core)
        let chat = plugin.chats.findOrCreate(for: plugin.terminals[0])

        #expect(await plugin.send("  mira los logs ", to: chat))
        #expect(core.texts == ["mira los logs"])
        let kept = try #require(plugin.chats.chat(id: chat.id))
        #expect(kept.messages.map(\.kind) == [.user] && kept.messages.first?.text == "mira los logs")
        #expect(kept.mark == "Listo para lo que quieras.")

        core.screens["t12"] = "⏺ Listo para lo que quieras.\n\n⏺ No hay errores en los logs."
        core.status("t12", "working")
        core.status("t12", "done")
        await Self.until { Self.agentTexts(plugin) == ["No hay errores en los logs."] }
        #expect(Self.agentTexts(plugin) == ["No hay errores en los logs."])
        #expect(heard.replies.isEmpty)

        // No live terminal: nothing goes.
        var gone = chat
        gone.address = "t99"
        #expect(await plugin.send("hola", to: gone) == false)
        withExtendedLifetime(registry) {}
    }

    @Test func filesGoBesideTheTerminalAndTheirPathsInTheMessage() async throws {
        let core = FakeHcCore()
        let chats = AgentChatStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let (plugin, registry, _) = await Self.connected(core, chats: chats)
        let chat = plugin.chats.findOrCreate(for: plugin.terminals[0])
        let pdf = try ChatFile.file(named: "mi informe.pdf", data: Data("pdf".utf8))

        #expect(await plugin.send(" mira esto ", files: [pdf], to: chat))
        #expect(core.puts.count == 1)
        #expect(core.puts.first?["terminal"] as? String == "t12")
        #expect(core.puts.first?["name"] as? String == "mi-informe.pdf")
        #expect(core.puts.first?["data"] as? String == Data("pdf".utf8).base64EncodedString())
        #expect(core.texts == ["mira esto /tmp/hc-put/mi-informe.pdf"])
        // The chat keeps the text as written and the attachment beside it, and so does its file.
        let kept = try #require(plugin.chats.chat(id: chat.id)?.messages.last)
        #expect(kept.text == "mira esto")
        #expect(kept.attachments == [ChatAttachment(name: "mi-informe.pdf", path: "/tmp/hc-put/mi-informe.pdf")])
        #expect(CallLine(kept).attachments.map(\.path) == ["/tmp/hc-put/mi-informe.pdf"])
        let reloaded = AgentChatStore(directory: chats.directory)
        #expect(reloaded.chat(id: chat.id)?.messages.last?.attachments == kept.attachments)

        // Only a file: the message is its path.
        #expect(await plugin.send("", files: [pdf], to: chat))
        #expect(core.texts.last == "/tmp/hc-put/mi-informe.pdf")
        // Nothing at all: nothing goes.
        #expect(await plugin.send("  ", files: [], to: chat) == false)
        withExtendedLifetime(registry) {}
    }

    @Test func dileAGoesToTheChatAndItsAnswerArrivesThere() async throws {
        let core = FakeHcCore()
        let (plugin, registry, heard) = await Self.connected(core)
        let claim = try #require(registry.claimDirected("vozkey tab dos, corre los tests"))
        #expect(await registry.perform(claim.id, claim.action, args: claim.args) == .done)
        await Self.until { core.texts == ["corre los tests"] }
        let chat = try #require(plugin.chat(of: plugin.terminals[0]))
        #expect(chat.messages.map(\.text) == ["corre los tests"])
        #expect(chat.mark == "")

        core.screens["t12"] = "⏺ ¿Ejecuto make test?"
        core.status("t12", "working")
        core.status("t12", "blocked")
        await Self.until { !heard.spoken.isEmpty && !Self.agentTexts(plugin).isEmpty }
        #expect(Self.agentTexts(plugin) == ["¿Ejecuto make test?"])
        // The spoken notice stays, and the chat needs you.
        #expect(heard.spoken == ["vozkey / tab 2 espera tu respuesta"])
        #expect(plugin.needsYou(try #require(plugin.chat(of: plugin.terminals[0]))))
        withExtendedLifetime(registry) {}
    }
}
