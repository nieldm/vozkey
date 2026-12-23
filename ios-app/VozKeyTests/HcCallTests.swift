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

    @Test func aCallSendsWhatIsSaidAndReadsTheAnswer() async throws {
        let reply: (String) -> [String] = { line in
            let request = FakeLineStream.request(line)
            let result = switch request.method {
            case "hello": #"{"generation":1,"version":"0.1.23","core":{"id":"x","name":"occulus"},"framed":false,"methods":[],"features":[]}"#
            case "events.subscribe": #"""
                {"seq":1,"terminals":[{"address":"t12","state":"live","labels":{"where":"vozkey / tab 2"},"status":{"state":"idle"}},
                {"address":"t13","state":"live","labels":{"where":"web / 1"},"status":{"state":"working"}}]}
                """#.replacingOccurrences(of: "\n", with: "")
            case "terminal.send": #"{"turn":4,"status":"working"}"#
            case "terminal.read": #"{"text":"⏺ Hay tres Agentes trabajando.\n"}"#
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
        var replies: [String] = [], spoken: [String] = [], shown: [String] = [], listens = 0
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.outputs = PluginOutputs(speak: { text, _ in spoken.append(text) }, show: { shown.append($0) },
                                         locale: { Locale(identifier: "es_ES") },
                                         reply: { replies.append($0) }, listen: { listens += 1 })
        registry.setActive(plugin.id, true)
        plugin.host = "mac.local"
        plugin.user = "me"
        plugin.listen()
        while plugin.terminals.isEmpty { await Task.yield() }

        await plugin.startCall("t12")
        #expect(registry.activeCall != nil)
        #expect(plugin.call?.title == "vozkey / tab 2")
        #expect(listens == 1)

        await plugin.say("¿qué agentes trabajan?")
        #expect(streams.flatMap(\.sent).contains { $0.contains("terminal.send") && $0.contains("qué agentes trabajan") })
        #expect(plugin.call?.waiting == true)

        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":2,"terminal":"t13","type":"status","data":{"status":{"state":"done"}}}}"#)
        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":3,"terminal":"t12","type":"status","data":{"status":{"state":"working"}}}}"#)
        streams[0].push(#"{"jsonrpc":"2.0","method":"event","params":{"seq":4,"terminal":"t12","type":"status","data":{"status":{"state":"done"}}}}"#)
        while replies.isEmpty { await Task.yield() }
        #expect(replies == ["Hay tres Agentes trabajando."])
        #expect(plugin.call?.lines.map(\.text) == ["¿qué agentes trabajan?", "Hay tres Agentes trabajando."])
        #expect(plugin.call?.waiting == false)
        #expect(spoken.isEmpty)
        #expect(shown.contains("web / 1 terminó"))

        plugin.hangUp()
        #expect(registry.activeCall == nil)
    }
}
