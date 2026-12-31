import Foundation
import Testing
@testable import VozKey

/// Terminal names, «dile a» requests, last answers, spoken notices and the plugin end to end on a fake `hc connect`.
@MainActor
struct HcPluginTests {
    static func terminal(_ address: String, place: String? = nil, name: String? = nil, title: String? = nil,
                         state: String = "live", status: String? = "done") -> HcTerminal {
        HcTerminal(address: address, name: name, title: title, state: state, labels: place.map { ["where": $0] } ?? [:],
                   status: status.map { HcStatus(state: $0) }, foreground: nil)
    }

    let terminals = [
        terminal("t7", place: "lets-vr-vibe-unity / 1", title: "Poteto-mode agent style"),
        terminal("t12", place: "vozkey / tab 2"),
        terminal("t13", place: "vozkey / tab 3", status: nil),
        terminal("work/t1", place: "backend / 1", name: "api"),
        terminal("t9", place: "old / 1", state: "finished"),
    ]

    @Test func aTerminalIsNamedByItsPlaceProjectNameOrAddress() {
        #expect(HcSpeech.matches("Vozkey tab dos", in: terminals).map(\.address) == ["t12"])
        #expect(HcSpeech.matches("lets vr vibe unity", in: terminals).map(\.address) == ["t7"])
        #expect(HcSpeech.matches("API", in: terminals).map(\.address) == ["work/t1"])
        #expect(HcSpeech.matches("t 7", in: terminals).map(\.address) == ["t7"])
        #expect(HcSpeech.matches("t1", in: terminals).map(\.address) == ["work/t1"])
        // Agentes first: «vozkey» fits t12 and t13, only t12 runs one.
        #expect(HcSpeech.matches("vozkey", in: terminals).map(\.address) == ["t12"])
        #expect(HcSpeech.matches("old", in: terminals).isEmpty)
    }

    @Test func dileATakesTheLongestNameThenTheMessage() {
        #expect(HcSpeech.request("vozkey tab dos, corre los tests", terminals: terminals, english: false)
                == .send(terminal: "t12", text: "corre los tests"))
        #expect(HcSpeech.request("api para", terminals: terminals, english: false) == .interrupt(terminal: "work/t1"))
        #expect(HcSpeech.request("api, léeme la respuesta.", terminals: terminals, english: false) == .read(terminal: "work/t1"))
        #expect(HcSpeech.request("api", terminals: terminals, english: false) == .refuse("¿Qué le digo a «api»?"))
        #expect(HcSpeech.request("mac hola", terminals: terminals, english: false) == nil)
    }

    @Test func dileAlAgenteAlwaysNamesAnAgente() {
        #expect(VoiceCommand.agentWords("Dile al agente vozkey, corre los tests") == "vozkey, corre los tests")
        #expect(VoiceCommand.agentWords("dilial agente api para") == "api para")
        #expect(VoiceCommand.agentWords("tell the agent api read") == "api read")
        #expect(VoiceCommand.agentWords("dile a Mac hola") == nil)
        #expect(VoiceCommand.agentWords("dile a la gente hola") == nil)
        let words = VoiceCommand.agentWords("dile al agente api lee") ?? ""
        #expect(HcSpeech.request(words, terminals: terminals, english: false) == .read(terminal: "work/t1"))
    }

    @Test func anAgenteNamedLikeAHuecoIsFlagged() {
        let clashes = HcSpeech.clashes(terminals, huecos: ["Mac", "API", "Vozkey tab dos"])
        #expect(clashes == ["work/t1": "API", "t12": "Vozkey tab dos"])
        #expect(HcSpeech.clashes(terminals, huecos: ["old"]).isEmpty)
    }

    @Test func theVoiceLabelIsMatchedFirst() {
        var named = terminals
        named[0].labels["voz"] = "api"
        // «api» is work/t1's name, but t7's voice name wins.
        #expect(HcSpeech.matches("api", in: named).map(\.address) == ["t7"])
        #expect(named[0].spokenName == "api")
        #expect(HcSpeech.matches("lets vr vibe unity", in: named).map(\.address) == ["t7"])
        named[0].labels["voz"] = "  "
        #expect(named[0].voiceName == nil)
        named[0].labels["voz"] = "tests"
        #expect(HcSpeech.clashes(named, huecos: ["Tests"]) == ["t7": "Tests"])
    }

    @Test func theVoiceLabelIsSetAndRemoved() throws {
        func json(_ label: HcParams.Label) throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return String(decoding: try encoder.encode(label), as: UTF8.self)
        }
        #expect(try json(.voice("t7", " tests ", timbre: .male(1))) == #"{"labels":{"timbre":"male-1","voz":"tests"},"terminal":"t7"}"#)
        #expect(try json(.voice("work/t1", "", timbre: nil)) == #"{"labels":{"timbre":"","voz":""},"terminal":"work\/t1"}"#)
    }

    @Test func aNameOfSeveralAgentsIsRefused() {
        let two = terminals + [Self.terminal("t20", place: "vozkey / tab 9")]
        guard case .refuse(let answer) = HcSpeech.request("vozkey hola", terminals: two, english: false) else {
            Issue.record("expected a refusal")
            return
        }
        #expect(answer.contains("vozkey / tab 2") && answer.contains("vozkey / tab 9"))
    }

    @Test func theLastAnswerIsTheLastClaudeBlockWithoutThePromptBox() {
        let screen = """
        ⏺ Bash(git status)
          ⎿  clean

        ⏺ Actualicé el plan:

          - Taché los pasos 2 y 4.

          ¿Hago el commit?

        ✻ Cogitated for 9s · done 7:17 PM

        ──────────────────────────────
        ❯ sí
        ──────────────────────────────
          [Opus] vozkey
        """
        #expect(HcSpeech.lastAnswer(screen) == "Actualicé el plan:\n\n- Taché los pasos 2 y 4.\n\n¿Hago el commit?")
        #expect(HcSpeech.lastAnswer("$ make\nok\n\nBuild done\nin 3s\n\n") == "Build done\nin 3s")
        #expect(HcSpeech.lastAnswer(String(repeating: "a", count: 20), limit: 5) == "aaaaa…")
    }

    @Test func doneBlockedAndErrorAreSpoken() {
        #expect(HcSpeech.notice(HcStatus(state: "done"), of: "vozkey", english: false) == "vozkey terminó")
        #expect(HcSpeech.notice(HcStatus(state: "blocked", msg: "¿Permitir Bash?"), of: "api", english: false)
                == "api espera tu respuesta: ¿Permitir Bash?")
        #expect(HcSpeech.notice(HcStatus(state: "error"), of: "api", english: true) == "api failed")
        #expect(HcSpeech.notice(HcStatus(state: "working"), of: "api", english: false) == nil)
    }

    @Test func agentsAreListedByMachineTheMacFirst() {
        #expect(HcSpeech.agentList(terminals, core: "occulus", english: false)
                == "En occulus: lets-vr-vibe-unity / 1, terminado; vozkey / tab 2, terminado. En work: api, terminado.")
    }

    /// The plugin on a fake `hc connect` that answers hello, subscribe and send.
    @Test func thePluginSendsSaysNoticesAndKeepsTheLastTerminal() async throws {
        let reply: (String) -> [String] = { line in
            let request = FakeLineStream.request(line)
            let result = switch request.method {
            case "hello": #"{"generation":1,"version":"0.1.23","core":{"id":"x","name":"occulus"},"framed":false,"methods":[],"features":[]}"#
            case "events.subscribe": #"{"seq":1,"terminals":[{"address":"t12","state":"live","labels":{"where":"vozkey / tab 2","voz":"Mateo"}}]}"#
            case "terminal.send": #"{"turn":4,"status":"idle"}"#
            case "terminal.read": #"{"text":"⏺ Los tests pasan.\n"}"#
            default: "{}"
            }
            return [#"{"jsonrpc":"2.0","id":\#(request.id),"result":\#(result)}"#]
        }
        var streams: [FakeLineStream] = []
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in
            let stream = FakeLineStream()
            stream.reply = reply
            streams.append(stream)
            return stream
        }
        var spoken: [String] = [], voices: [PluginVoice?] = []
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.outputs = PluginOutputs(speak: { text, _, voice in spoken.append(text); voices.append(voice) },
                                         locale: { Locale(identifier: "es_ES") })
        registry.setActive(plugin.id, true)
        plugin.host = "mac.local"
        plugin.user = "me"
        plugin.listen()
        while plugin.terminals.isEmpty { await Task.yield() }

        let claim = try #require(registry.claimDirected("vozkey, corre los tests"))
        #expect(claim.action == HcPlugin.send && claim.args == ["terminal": "t12", "text": "corre los tests"])
        #expect(await registry.perform(claim.id, claim.action, args: claim.args) == .done)
        func sent() -> [String] { streams.flatMap(\.sent) }
        while !sent().contains(where: { $0.contains("terminal.send") }) { await Task.yield() }
        #expect(sent().contains { $0.contains(#""text":"corre los tests""#) })
        #expect(plugin.lastTerminal == "t12")

        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":2,"terminal":"t12","type":"status","data":{"status":{"state":"blocked"}}}}"#)
        while spoken.isEmpty { await Task.yield() }
        // VozKey's notice about Mateo in the voice of «Respuesta hablada»; what «lee la respuesta» reads, in his.
        #expect(spoken == ["Mateo espera tu respuesta"])
        #expect(registry.claimDirected("mac hola") == nil)
        #expect(await registry.perform(plugin.id, HcPlugin.read, args: [:]) == .done)
        while spoken.count < 2 { await Task.yield() }
        #expect(spoken.last == "Los tests pasan.")
        #expect(voices == [nil, .male(1)])
    }

    /// An Agente outside the Llamada stops working: its notice and its answer go to the notification, which opens its chat.
    @Test func aFinishedAgentNotifiesWithItsAnswer() async throws {
        let reply: (String) -> [String] = { line in
            let request = FakeLineStream.request(line)
            let result = switch request.method {
            case "hello": #"{"generation":1,"version":"0.1.23","core":{"id":"x","name":"occulus"},"framed":false,"methods":[],"features":[]}"#
            case "events.subscribe": #"{"seq":1,"terminals":[{"address":"t12","state":"live","labels":{"voz":"Mateo"},"status":{"state":"working"}}]}"#
            case "terminal.read": #"{"text":"⏺ Los tests pasan.\n"}"#
            default: "{}"
            }
            return [#"{"jsonrpc":"2.0","id":\#(request.id),"result":\#(result)}"#]
        }
        var streams: [FakeLineStream] = []
        let chats = AgentChatStore(directory: nil)
        let plugin = HcPlugin(chats: chats) { _, _ in
            let stream = FakeLineStream()
            stream.reply = reply
            streams.append(stream)
            return stream
        }
        var notified: [[String?]] = []
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.outputs = PluginOutputs(notify: { notified.append([$0, $1, $2]) }, locale: { Locale(identifier: "es_ES") })
        registry.setActive(plugin.id, true)
        plugin.host = "mac.local"
        plugin.user = "me"
        plugin.listen()
        while plugin.terminals.isEmpty { await Task.yield() }
        let chat = chats.findOrCreate(for: try #require(plugin.terminals.first))
        chats.update(chat.id) { $0.mark = "" }

        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":2,"terminal":"t12","type":"status","data":{"status":{"state":"done"}}}}"#)
        while notified.isEmpty { await Task.yield() }
        #expect(notified == [["Mateo terminó", "Los tests pasan.", "t12"]])
    }

    /// An Agente's voice: the one chosen in its sheet («timbre»), else its name's if VozKey gives it, else none.
    @Test func theChosenVoiceWinsOverTheNamesAndOtherNamesHaveNone() {
        var agent = Self.terminal("t20", name: "sofia")
        #expect(agent.voice == .female(0))
        agent.labels["voz"] = "Diego"
        #expect(agent.voice == .male(0))
        agent.labels["timbre"] = "female-1"
        #expect(agent.timbre == .female(1) && agent.voice == .female(1))
        agent.labels["timbre"] = "grave"
        #expect(agent.timbre == nil && agent.voice == .male(0))
        agent.labels = ["voz": "tests"]
        #expect(agent.voice == nil)
        #expect(Self.terminal("t21", place: "vozkey / tab 2").voice == nil)
    }

    /// A tab with a name of its own names the terminal; «1» and Herdr's «tab 2» do not.
    @Test func theTabNameIsTheSpokenName() {
        var pablito = Self.terminal("t20", place: "lets-vr-vibe-unity / Pablito")
        #expect(pablito.tabName == "Pablito")
        #expect(pablito.spokenName == "Pablito")
        #expect(HcSpeech.matches("pablito", in: terminals + [pablito]).map(\.address) == ["t20"])
        pablito.labels["voz"] = "pablo"
        #expect(pablito.spokenName == "pablo")
        #expect(Self.terminal("t1", place: "backend / 1").tabName == nil)
        #expect(Self.terminal("t2", place: "vozkey / tab 2").tabName == nil)
        #expect(Self.terminal("t3", place: "vozkey / Tab 2").spokenName == "vozkey / Tab 2")
    }

    /// Every «⏺» block that is not a tool call, in order, without the prompt box.
    @Test func everyAnswerOnTheScreenInOrder() {
        let screen = """
        ⏺ Miro el código.

        ⏺ Read(Dictation.swift)
          ⎿  Read 40 lines

        ⏺ Ya lo tengo: falta el sonido.

        ──────────────────────────────
        ❯ vale
        ──────────────────────────────
        """
        #expect(HcSpeech.answers(screen) == ["Miro el código.", "Ya lo tengo: falta el sonido."])
        #expect(HcSpeech.lastAnswer(screen) == "Ya lo tengo: falta el sonido.")
        // While it works: a message followed by a tool call is finished; the last one may still grow.
        #expect(HcSpeech.finishedAnswers("⏺ Miro el código.\n\n⏺ Bash(ls)\n\n⏺ Ya casi") == ["Miro el código."])
        // A background task's notice is not a message.
        #expect(HcSpeech.answers("⏺ Background command \"Run flows\" completed (exit code 0)\n\n⏺ Listo.") == ["Listo."])
        // The running tool's «⏺» blinked off: its line still ends the message.
        #expect(HcSpeech.answers("⏺ Miro el código.\n\n  Bash(ls)\n  ⎿  Running…\n") == ["Miro el código."])
        // A collapsed tool line ends it too.
        #expect(HcSpeech.answers("⏺ Miro el código.\n\n  Searching for 1 pattern… (ctrl+o to expand)\n") == ["Miro el código."])
    }

    @Test func aMessageReadAgainWithItsLinesBrokenElsewhereIsTheSame() {
        #expect(HcPlugin.sameMessage("Con el teclado abierto, el último\nmensaje queda cortado.",
                                     "Con el teclado abierto, el último mensaje\nqueda cortado."))
        #expect(HcPlugin.sameMessage("Con el teclado abierto, el último mensaje", "Con el teclado abierto,\nel último mensaje queda cortado."))
        #expect(!HcPlugin.sameMessage("Con el teclado abierto, el último mensaje", "Con el teclado cerrado, el último mensaje"))
    }
}
