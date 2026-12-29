import Foundation
import Testing
@testable import VozKey

/// The Llamada with one Agente on a fake `hc connect`: what is said goes to it, its answer is read
/// with `reply` when it is done, the other Agentes are only shown, and «colgar» is heard.
@MainActor
struct HcCallTests {
    @Test(arguments: ["Colgar.", "cuelga", "Terminar llamada", "hang up"])
    func hangUpPhrases(_ text: String) {
        #expect(PluginCall.isHangUp(text))
    }

    @Test(arguments: ["colgar el cuadro", "no cuelgues", "llamada"])
    func otherTextIsNoHangUp(_ text: String) {
        #expect(!PluginCall.isHangUp(text))
    }

    @Test(arguments: ["Más detalle.", "dame más detalles", "more detail"])
    func moreDetailPhrases(_ text: String) {
        #expect(PluginCall.isMoreDetail(text))
    }

    @Test func aCallSendsWhatIsSaidAndReadsTheAnswer() async throws {
        let (plugin, replies, registry) = try await converse(answer: "Hay tres Agentes trabajando.")
        // Its name is no list name: the voice of «Respuesta hablada».
        #expect(replies().map(\.voice) == [nil])
        plugin.hangUp()
        #expect(registry.activeCall == nil)
    }

    /// Sofía's own words in her voice: her answer, «más detalle» and what «lee la respuesta» reads; what VozKey says
    /// about her in the voice of «Respuesta hablada». A voice chosen in her sheet wins over her name's.
    @Test func theAgentesOwnWordsAreSaidInItsVoice() async throws {
        let long = String(repeating: "Cambié el archivo y pasé los tests. ", count: 12).trimmingCharacters(in: .whitespaces)
        let (plugin, replies, registry) = try await converse(answer: long, summary: "Cambió el archivo.", voz: "Sofía")
        #expect(plugin.call?.title == "Sofía")
        #expect(replies().map(\.voice) == [.female(0)])
        await plugin.say("Más detalle.")
        #expect(replies().last?.text == long && replies().last?.voice == .female(0))
        await plugin.say("lee la respuesta")
        #expect(replies().last?.voice == .female(0))
        plugin.call?.lines.append(CallLine(fromUser: false, text: "corto"))
        await plugin.say("Más detalle.")
        #expect(replies().last?.text == "Esa era toda la respuesta" && replies().last?.voice == nil)
        plugin.terminals[0].labels["timbre"] = "male-0"
        await plugin.say("lee la respuesta")
        #expect(replies().last?.voice == .male(0))
        withExtendedLifetime(registry) {}
    }

    @Test func aLongAnswerIsSummarizedAndMoreDetailReadsItWhole() async throws {
        let long = String(repeating: "Cambié el archivo y pasé los tests. ", count: 12).trimmingCharacters(in: .whitespaces)
        let (plugin, replies, registry) = try await converse(answer: long, summary: "Cambió el archivo y pasan los tests.")
        #expect(plugin.call?.lines.last?.detail == long)
        await plugin.say("Más detalle.")
        #expect(replies().last?.text == long)
        // The screen already shows it whole: «más detalle» reads it, with no line of its own.
        #expect(plugin.call?.lines.last?.text == "Cambió el archivo y pasan los tests.")
        #expect(plugin.call?.lines.count == 3)
        withExtendedLifetime(registry) {}
    }

    /// Calls t12, says one thing, and has it answer `answer`; checks what is read and shown.
    @discardableResult
    func converse(answer: String, summary: String? = nil, voz: String? = nil)
        async throws -> (HcPlugin, () -> [(text: String, voice: PluginVoice?)], PluginRegistry) {
        let screen = "⏺ " + answer + "\n"
        let encoded = String(data: try JSONEncoder().encode(["text": screen]), encoding: .utf8) ?? "{}"
        let labels = #""where":"vozkey / tab 2""# + (voz.map { #","voz":"\#($0)""# } ?? "")
        let reply: (String) -> [String] = { line in
            let request = FakeLineStream.request(line)
            let result = switch request.method {
            case "hello": #"{"generation":1,"version":"0.1.23","core":{"id":"x","name":"occulus"},"framed":false,"methods":[],"features":[]}"#
            case "events.subscribe": #"""
                {"seq":1,"terminals":[{"address":"t12","state":"live","labels":{\#(labels)},"status":{"state":"idle"}},
                {"address":"t13","state":"live","labels":{"where":"web / 1"},"status":{"state":"working"}}]}
                """#.replacingOccurrences(of: "\n", with: "")
            case "terminal.send": #"{"turn":4,"status":"working"}"#
            case "terminal.read": encoded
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
        var replies: [(text: String, voice: PluginVoice?)] = [], spoken: [String] = [], shown: [String] = [], listens = 0
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.outputs = PluginOutputs(speak: { text, _, _ in spoken.append(text) }, show: { shown.append($0) },
                                         locale: { Locale(identifier: "es_ES") },
                                         reply: { replies.append(($0, $1)) }, listen: { listens += 1 }, summarize: { _ in summary })
        registry.setActive(plugin.id, true)
        plugin.host = "mac.local"
        plugin.user = "me"
        plugin.listen()
        while plugin.terminals.isEmpty { await Task.yield() }

        await plugin.startCall("t12")
        #expect(registry.activeCall != nil)
        #expect(plugin.call?.title == voz ?? "vozkey / tab 2")
        #expect(listens == 1)

        await plugin.say("¿qué agentes trabajan?")
        #expect(streams.flatMap(\.sent).contains { $0.contains("terminal.send") && $0.contains("qué agentes trabajan") })
        #expect(plugin.call?.waiting == true)

        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":2,"terminal":"t13","type":"status","data":{"status":{"state":"done"}}}}"#)
        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":3,"terminal":"t12","type":"status","data":{"status":{"state":"working"}}}}"#)
        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":4,"terminal":"t12","type":"status","data":{"status":{"state":"\#(summary == nil ? "done" : "idle")"}}}}"#)
        while replies.isEmpty { await Task.yield() }
        let read = summary ?? answer
        #expect(replies.map(\.text) == [read])
        #expect(plugin.call?.lines.map(\.text) == ["", "¿qué agentes trabajan?", read])
        #expect(plugin.call?.waiting == false)
        #expect(spoken.isEmpty)
        #expect(shown.contains("web / 1 terminó"))
        return (plugin, { replies }, registry)
    }
}

@MainActor
struct CallByVoiceTests {
    @Test func theNameAfterLlamaAIsTheCallee() {
        #expect(PluginCall.callee(in: "Llama al agente Pedro.") == "pedro")
        #expect(PluginCall.callee(in: "llama a vozkey tab 2") == "vozkey tab 2")
        #expect(PluginCall.callee(in: "Llamar a Lucía.") == "lucia")
        #expect(PluginCall.callee(in: "hola llama a Pedro") == nil)
    }

    @Test func onlyAWholeAgentNameStartsACall() async {
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in FakeLineStream() }
        plugin.terminals = [HcPluginTests.terminal("t12", place: "vozkey / tab 2", name: "pedro"),
                            HcPluginTests.terminal("t13", place: "web / 1")]
        #expect(await plugin.startCall(named: "juan mañana") == false)
        #expect(plugin.call == nil)
        #expect(await plugin.startCall(named: "pedro") == true)
        #expect(plugin.call?.title == "pedro")
    }
}

@MainActor
struct HcNoticeTests {
    @Test func onlyWhatNeedsYouIsSpokenByDefault() {
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in FakeLineStream() }
        #expect(plugin.notices == .attention)
        #expect(!plugin.shouldSpeak("t12", state: "done"))
        #expect(plugin.shouldSpeak("t12", state: "blocked"))
        #expect(plugin.shouldSpeak("t13", state: "error"))
        plugin.notices = .none
        #expect(!plugin.shouldSpeak("t14", state: "blocked"))
    }

    @Test func aRepeatWithinAMinuteIsOnlyShown() {
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in FakeLineStream() }
        plugin.notices = .all
        let now = ContinuousClock.now
        #expect(plugin.shouldSpeak("t12", state: "done", now: now))
        #expect(!plugin.shouldSpeak("t12", state: "done", now: now + .seconds(20)))
        #expect(plugin.shouldSpeak("t12", state: "blocked", now: now + .seconds(20)))
        #expect(plugin.shouldSpeak("t12", state: "done", now: now + .seconds(61)))
    }
}

struct SummaryCheckTests {
    @Test func placeholdersAndTheCopiedExampleAreRejected() {
        #expect(!PostProcessor.isUsableSummary("He cambiado… Encontré… ¿Lo he entendido bien?"))
        #expect(!PostProcessor.isUsableSummary("Arreglé el fallo del login, el token duraba cinco minutos en vez de un día."))
        #expect(!PostProcessor.isUsableSummary("Vale."))
        #expect(PostProcessor.isUsableSummary("Entendí los dos issues: el Historial con las llamadas y las llamadas por Bluetooth. ¿Los creo?"))
    }
}

struct SpeakableTests {
    @Test func linksPathsAndCodeAreNotRead() {
        let text = "Listo. Abrí https://github.com/nieldm/vozkey/issues/64 y cambié `HcPlugin+Call.swift` en ios-app/VozKey/App/CallView.swift:12. "
            + "Mira ~/Projects/vozkey o **www.example.com**. ¿Sigo?"
        let spoken = HcSpeech.speakable(text)
        #expect(!spoken.contains("http") && !spoken.contains("/") && !spoken.contains(".swift") && !spoken.contains("www") && !spoken.contains("*"))
        #expect(spoken.hasPrefix("Listo. Abrí"))
        #expect(spoken.hasSuffix("¿Sigo?"))
    }

    /// A long answer shows its first lines, with «Ver más» for the rest.
    @Test func aLongAnswerIsCutOnScreen() {
        #expect(!CallView.isLong("Hecho."))
        #expect(CallView.isLong(String(repeating: "línea\n", count: 13)))
        #expect(CallView.isLong(String(repeating: "a", count: 701)))
    }
}
