import Foundation
import Testing
@testable import VozKey

/// New Agentes: the random name, the spoken request and the `terminal.run` that starts `claude`.
@MainActor
struct HcNewAgentTests {
    let folders = ["/Users/me/Projects/vozkey", "/Users/me/Projects/lets-vr-vibe-unity"]

    @Test func theNameAvoidsTakenOnesAndTheSlugIsPlain() {
        let taken = Set(HcNewAgent.names.dropLast().map(HcSpeech.fold))
        #expect(HcNewAgent.pick(avoiding: taken) == "Felipe")
        #expect(HcNewAgent.pick(avoiding: Set(HcNewAgent.names.map(HcSpeech.fold))) == nil)
        #expect(HcNewAgent.slug("Álvaro") == "alvaro")
    }

    @Test func theInstructionsGetTheNameAndTheLanguage() {
        let text = HcNewAgent.instructions(HcNewAgent.spanishInstructions, name: "Lucía",
                                           language: HcNewAgent.languageName(Locale(identifier: "es-ES")))
        #expect(text.hasPrefix("Te llamas Lucía."))
        #expect(text.hasSuffix("Responde en español."))
        #expect(HcNewAgent.languageName(Locale(identifier: "en-US")) == "English")
    }

    @Test func aRequestNamesTheFolderAndTheTask() {
        #expect(HcNewAgent.request("Contratar agente en voz key para revisar el issue 67.", folders: folders)
                == .create(folder: folders[0], task: "Revisar el issue 67."))
        #expect(HcNewAgent.request("contrata un agente en lets vr vibe unity", folders: folders) == .create(folder: folders[1], task: ""))
        #expect(HcNewAgent.request("Contrata a un agente que mire los tests", folders: folders) == .create(folder: nil, task: "Mire los tests"))
        #expect(HcNewAgent.request("contrata un agente en marte", folders: folders) == .unknownFolder("marte"))
        #expect(HcNewAgent.request("Contratar agente.", folders: folders) == .create(folder: nil, task: ""))
        #expect(HcNewAgent.request("crea un agente en marte", folders: folders) == nil)
        #expect(HcNewAgent.request("hoy contratar un agente", folders: folders) == nil)
    }

    @Test func creatingRunsClaudeWithTheNameAndCallsIt() async throws {
        var stream: FakeLineStream?
        let plugin = HcPlugin { _, _ in
            let fake = FakeLineStream()
            fake.reply = { line in
                let request = FakeLineStream.request(line)
                let result = switch request.method {
                case "hello": #"{"generation":1,"version":"1","core":{"id":"x","name":"mac"}}"#
                case "terminal.run": #"{"address":"t30","state":"live","name":"x","labels":{"voz":"Lucía"},"cwd":"/Users/me/Projects/vozkey"}"#
                default: "{}"
                }
                return [#"{"jsonrpc":"2.0","id":\#(request.id),"result":\#(result)}"#]
            }
            stream = fake
            return fake
        }
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.outputs = PluginOutputs(locale: { Locale(identifier: "es_ES") })
        registry.setActive(plugin.id, true)
        plugin.host = "mac.local"
        plugin.user = "me"
        plugin.terminals = [HcTerminal(address: "t1", state: "live", labels: [:], cwd: folders[0])]

        #expect(await plugin.createAgentBySpeech("contrata un agente en vozkey para revisar el issue"))
        let run = try #require(stream?.sent.map(FakeLineStream.request).first { $0.method == "terminal.run" })
        let argv = run.params["argv"] as? [String] ?? []
        #expect(Array(argv.prefix(3)) == ["/bin/zsh", "-l", "-c"])
        #expect(argv[3] == #"exec claude --append-system-prompt "$1" "$2""#)
        #expect(argv[5].hasPrefix("Te llamas "))
        #expect(argv.last == "Revisar el issue")
        #expect(run.params["cwd"] as? String == folders[0])
        #expect(run.params["no_parent"] as? Bool == true)
        #expect((run.params["labels"] as? [String: String])?["origen"] == "vozkey")
        #expect(plugin.call?.title == "Lucía")
        #expect(plugin.call?.lines.first?.text == "Revisar el issue")
        #expect(plugin.lastFolder == folders[0])
        plugin.hangUp()
        withExtendedLifetime(registry) {}
    }
}
