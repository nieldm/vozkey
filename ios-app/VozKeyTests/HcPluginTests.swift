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
            case "events.subscribe": #"{"seq":1,"terminals":[{"address":"t12","state":"live","labels":{"where":"vozkey / tab 2"}}]}"#
            case "terminal.send": #"{"turn":4,"status":"idle"}"#
            default: "{}"
            }
            return [#"{"jsonrpc":"2.0","id":\#(request.id),"result":\#(result)}"#]
        }
        var streams: [FakeLineStream] = []
        let plugin = HcPlugin { _, _ in
            let stream = FakeLineStream()
            stream.reply = reply
            streams.append(stream)
            return stream
        }
        var spoken: [String] = []
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.outputs = PluginOutputs(speak: { text, _ in spoken.append(text) }, locale: { Locale(identifier: "es_ES") })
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

        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":2,"terminal":"t12","type":"status","data":{"status":{"state":"done"}}}}"#)
        while spoken.isEmpty { await Task.yield() }
        #expect(spoken == ["vozkey / tab 2 terminó"])
        #expect(registry.claimDirected("mac hola") == nil)
    }
}
