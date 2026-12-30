import Foundation
import Testing
@testable import VozKey

/// New Agentes: the random name, the spoken request and the `terminal.run` that starts `claude`.
@MainActor
struct HcNewAgentTests {
    let folders = ["/Users/me/Projects/vozkey", "/Users/me/Projects/lets-vr-vibe-unity"]
    var core: [HcNewAgent.Machine] { [HcNewAgent.Machine(name: nil, folders: folders)] }

    @Test func theNameAvoidsTakenOnesAndTheSlugIsPlain() {
        let taken = Set(HcNewAgent.names.dropLast().map(HcSpeech.fold))
        #expect(HcNewAgent.pick(avoiding: taken) == "Felipe")
        #expect(HcNewAgent.pick(avoiding: Set(HcNewAgent.names.map(HcSpeech.fold))) == nil)
        #expect(HcNewAgent.slug("Álvaro") == "alvaro")
    }

    /// Half of the names each gender, the two voices of each in turn, Sofía, Elena and Mateo as Kitten's own.
    @Test func eachNameHasAVoiceOfItsGenderInTurn() {
        #expect(HcNewAgent.voices.count == 40)
        for gender in [PluginVoice.Gender.female, .male] {
            let variants = HcNewAgent.voices.map(\.voice).filter { $0.gender == gender }.map(\.variant)
            #expect(variants.count == 20)
            #expect(zip(variants, variants.dropFirst()).allSatisfy { $0 != $1 && Set([$0, $1]) == [0, 1] })
        }
        #expect(HcNewAgent.voice(of: "Sofía") == .female(0))
        #expect(HcNewAgent.voice(of: "elena") == .female(1))
        #expect(HcNewAgent.voice(of: "MATEO") == .male(1))
        #expect(HcNewAgent.voice(of: "Diego") == .male(0))
        #expect(HcNewAgent.voice(of: "alvaro") == .male(1))
        #expect(HcNewAgent.voice(of: "tests") == nil)
        #expect(HcNewAgent.voice(of: "Pedro") == nil)
    }

    @Test func theInstructionsGetTheNameAndTheLanguage() {
        let text = HcNewAgent.instructions(HcNewAgent.spanishInstructions, name: "Lucía",
                                           language: HcNewAgent.languageName(Locale(identifier: "es-ES")))
        #expect(text.hasPrefix("Te llamas Lucía."))
        #expect(text.hasSuffix("Responde en español."))
        #expect(HcNewAgent.languageName(Locale(identifier: "en-US")) == "English")
    }

    @Test func aRequestNamesTheFolderAndTheTask() {
        #expect(HcNewAgent.request("Contratar agente en voz key para revisar el issue 67.", machines: core)
                == .create(machine: nil, folder: folders[0], task: "Revisar el issue 67."))
        #expect(HcNewAgent.request("contrata un agente en lets vr vibe unity", machines: core) == .create(machine: nil, folder: folders[1], task: ""))
        #expect(HcNewAgent.request("Contrata a un agente que mire los tests", machines: core) == .create(machine: nil, folder: nil, task: "Mire los tests"))
        #expect(HcNewAgent.request("contrata un agente en marte", machines: core) == .unknownFolder("marte"))
        #expect(HcNewAgent.request("Contratar agente.", machines: core) == .create(machine: nil, folder: nil, task: ""))
        #expect(HcNewAgent.request("crea un agente en marte", machines: core) == nil)
        #expect(HcNewAgent.request("hoy contratar un agente", machines: core) == nil)
    }

    @Test func aRequestFindsAFolderOrAMachineAmongTheMachines() {
        let machines = core + [HcNewAgent.Machine(name: "piepi", folders: ["/home/me/Projects/riftbound", "/home/me/vozkey"]),
                               HcNewAgent.Machine(name: "work", folders: [])]
        #expect(HcNewAgent.request("contrata un agente en riftbound para jugar", machines: machines)
                == .create(machine: "piepi", folder: "/home/me/Projects/riftbound", task: "Jugar"))
        #expect(HcNewAgent.request("contrata un agente en vozkey", machines: machines) == .create(machine: nil, folder: folders[0], task: ""))
        #expect(HcNewAgent.request("contratar agente en pie pi para mirar los logs", machines: machines)
                == .create(machine: "piepi", folder: nil, task: "Mirar los logs"))
        #expect(HcNewAgent.request("contratar agente en work", machines: machines) == .create(machine: "work", folder: nil, task: ""))
        #expect(HcNewAgent.request("contratar agente en marte", machines: machines) == .unknownFolder("marte"))
    }

    @Test func theRemoteArgvPassesTheArgumentsAsArguments() {
        let prompt = #"Te llamas Lucía. it's "q" $HOME `id`; $(rm -rf x)"#
        let argv = HcPlugin.claudeArgv(["--append-system-prompt", prompt, "Revisa $PATH && salir"], on: "piepi")
        let script = HcPlugin.remoteClaudeArgv([])[2]
        #expect(Array(argv.prefix(2)) == ["/bin/sh", "-c"])
        #expect(argv[2] == script)
        #expect(script.contains(#"exec "${SHELL:-/bin/sh}" -l -i -c 'exec claude "$@"' sh "$@""#))
        #expect(Array(argv.suffix(4)) == ["sh", "--append-system-prompt", prompt, "Revisa $PATH && salir"])
        #expect(HcPlugin.claudeArgv(["x"], on: nil) == ["/bin/zsh", "-l", "-c", #"exec claude "$@""#, "zsh", "x"])
    }

    @Test func foldersAreEachMachinesLastOneFirst() {
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in FakeLineStream() }
        plugin.terminals = [HcTerminal(address: "t1", state: "live", labels: [:], cwd: folders[0]),
                            HcTerminal(address: "piepi/t1", state: "live", labels: [:], cwd: "/home/me/riftbound"),
                            HcTerminal(address: "piepi/t2", state: "live", labels: [:], cwd: "/home/me/vozkey"),
                            HcTerminal(address: "piepi/t3", state: "finished", labels: [:], cwd: "/home/me/old")]
        plugin.lastFolders = ["": folders[1], "piepi": "/home/me/vozkey"]
        plugin.machines = [HcMachine(name: "piepi", state: "connected"), HcMachine(name: "work", state: "connecting")]
        #expect(plugin.folders(on: nil) == [folders[1], folders[0]])
        #expect(plugin.folders(on: "piepi") == ["/home/me/vozkey", "/home/me/riftbound"])
        #expect(plugin.folders(on: "work").isEmpty)
        #expect(plugin.remotes == ["piepi"])
    }

    @Test func hiringOnAMachineRunsItThereInItsLastFolder() async throws {
        let (plugin, registry, sent) = connectedPlugin()
        plugin.terminals = [HcTerminal(address: "t1", state: "live", labels: [:], cwd: folders[0]),
                            HcTerminal(address: "piepi/t1", state: "live", labels: [:], cwd: "/home/me/riftbound")]
        plugin.machines = [HcMachine(name: "piepi", state: "connected")]

        #expect(await plugin.createAgentBySpeech("contrata un agente en piepi para mirar los logs"))
        let run = try #require(sent().map(FakeLineStream.request).first { $0.method == "terminal.run" })
        #expect(run.params["on"] as? String == "piepi")
        #expect(run.params["cwd"] as? String == "/home/me/riftbound")
        #expect((run.params["argv"] as? [String])?.first == "/bin/sh")
        #expect((run.params["argv"] as? [String])?.last?.hasSuffix(" Después: Mirar los logs") == true)
        let argv = run.params["argv"] as? [String] ?? []
        let session = try #require(argv.firstIndex(of: "--session-id").map { argv[$0 + 1] })
        let chat = try #require(plugin.chats.chats.last)
        #expect(chat.sessionID == session && chat.machine == "piepi" && chat.folder == "/home/me/riftbound")
        #expect(plugin.lastFolders["piepi"] == "/home/me/riftbound")
        #expect(plugin.lastFolders[""] == nil)
        plugin.hangUp()
        withExtendedLifetime(registry) {}
    }

    @Test func aMachineGoneIsSaidInPlainWords() async {
        let (plugin, registry, _) = connectedPlugin(runError: "machine_unknown")
        await #expect(throws: HcError.self) { try await plugin.createAgent(on: "piepi", in: nil, task: "") }
        let said = HcError.rpc(kind: "machine_unknown", message: "x").localizedDescription
        #expect(plugin.createState == .failed(.other(said)))
        #expect(!said.contains("machine_unknown"))
        withExtendedLifetime(registry) {}
    }

    /// A plugin on a fake core that answers `terminal.run` with t30, or with the error `runError`.
    private func connectedPlugin(runError: String? = nil, locale: String = "es_ES") -> (HcPlugin, PluginRegistry, () -> [String]) {
        var stream: FakeLineStream?
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in
            let fake = FakeLineStream()
            fake.reply = { line in
                let request = FakeLineStream.request(line)
                if request.method == "terminal.run", let runError {
                    return [#"{"jsonrpc":"2.0","id":\#(request.id),"error":{"code":-32000,"message":"x","data":{"kind":"\#(runError)"}}}"#]
                }
                let result = switch request.method {
                case "hello": #"{"generation":1,"version":"1","core":{"id":"x","name":"mac"}}"#
                case "terminal.run": #"{"address":"piepi/t30","state":"live","name":"x","labels":{"voz":"Lucía"}}"#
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
        registry.outputs = PluginOutputs(locale: { Locale(identifier: locale) })
        registry.setActive(plugin.id, true)
        plugin.host = "mac.local"
        plugin.user = "me"
        return (plugin, registry, { stream?.sent ?? [] })
    }

    /// The first message `terminal.run` gave claude: the last argument.
    private func firstMessage(_ sent: [String]) -> String? {
        (sent.map(FakeLineStream.request).first { $0.method == "terminal.run" }?.params["argv"] as? [String])?.last
    }

    @Test func aNewAgenteIsCalledAndAskedToGreetBeforeItsTask() async {
        let spanish = "Saluda en una frase: di tu nombre y que estás listo."
        let english = "Greet in one sentence: say your name and that you're ready."
        for (locale, said, greeting, then, task) in [
            ("es_ES", "contrata un agente", spanish, "", ""),
            ("es_ES", "contrata un agente para mirar los logs", spanish, " Después: ", "Mirar los logs"),
            ("en_US", "hire an agent", english, "", ""),
            ("en_US", "hire an agent to check the logs", english, " Then: ", "Check the logs"),
        ] {
            let (plugin, registry, sent) = connectedPlugin(locale: locale)
            #expect(await plugin.createAgentBySpeech(said))
            #expect(firstMessage(sent()) == greeting + then + task)
            #expect(plugin.call?.title == "Lucía")
            #expect(plugin.call?.waiting == true)
            #expect(plugin.call?.lines.filter { $0.callStarted == nil }.map(\.text) == (task.isEmpty ? [] : [task]))
            plugin.hangUp()
            withExtendedLifetime(registry) {}
        }
    }

    @Test func crearInTheSheetClosesItThenCallsTheAgente() async throws {
        let (plugin, registry, sent) = connectedPlugin()
        var callOnClose: PluginCall?? = .none
        try await plugin.hire(on: nil, in: "/Users/me/Projects/vozkey", task: "") { _ in callOnClose = .some(plugin.call) }
        #expect(callOnClose == .some(nil))
        #expect(firstMessage(sent()) == "Saluda en una frase: di tu nombre y que estás listo.")
        #expect(plugin.call?.title == "Lucía")
        #expect(plugin.call?.waiting == true)
        #expect(plugin.call?.lines.map { $0.callStarted != nil } == [true])
        plugin.hangUp()
        withExtendedLifetime(registry) {}
    }

    @Test func creatingRunsClaudeWithTheNameAndCallsIt() async throws {
        var stream: FakeLineStream?
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in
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
        #expect(argv[3] == #"exec claude "$@""#)
        #expect(argv[5] == "--session-id" && argv[7] == "--append-system-prompt")
        let session = try #require(UUID(uuidString: argv[6]))
        #expect(argv[8].hasPrefix("Te llamas "))
        #expect(argv.last == "Saluda en una frase: di tu nombre y que estás listo. Después: Revisar el issue")
        // Its chat keeps the session id with who it is, to resume it.
        let chat = try #require(plugin.chats.chats.last)
        #expect(chat.sessionID == argv[6] && UUID(uuidString: chat.sessionID ?? "") == session)
        #expect(chat.address == "t30" && chat.machine == nil && chat.folder == folders[0] && chat.name == "Lucía")
        #expect(plugin.chats.count == 1)
        #expect(run.params["cwd"] as? String == folders[0])
        #expect(run.params["on"] == nil)
        #expect(run.params["no_parent"] as? Bool == true)
        #expect((run.params["labels"] as? [String: String])?["origen"] == "vozkey")
        #expect(plugin.call?.title == "Lucía")
        #expect(plugin.call?.lines.last?.text == "Revisar el issue")
        #expect(plugin.lastFolders == ["": folders[0]])
        plugin.hangUp()
        withExtendedLifetime(registry) {}
    }
}
