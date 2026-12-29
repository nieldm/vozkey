import Foundation
import Testing
@testable import VozKey

/// `case plugin` in `VoiceCommand` and `PadAction`: saved data from before it still loads, and the
/// runners hand it to the registry, whose failures reach the Historial without stopping anything.
struct PluginActionTests {
    let storage = InMemoryStorage()
    let plugin = EchoPlugin()
    let board = FakeBoard()
    let history = HistoryStore(file: .temporaryDirectory.appending(path: "PluginActionTests-\(UUID()).jsonl"))

    func registry(active: Bool = true) -> PluginRegistry {
        let r = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                               secrets: { _ in InMemorySecretStore() }, timeout: .milliseconds(100))
        r.setActive("eco", active)
        r.outputs.type = { [board] in try await board.send(text: $0) }
        return r
    }

    func runner(_ plugins: PluginRegistry) -> CommandRunner {
        CommandRunner(link: board, board: { (0, []) }, stopDictation: { "" }, history: history, polish: { $0 }, plugins: plugins)
    }

    @Test func dataSavedBeforePluginsStillLoads() throws {
        let commands = #"[{"send":{}},{"switchTo":{"_0":"mac"}},{"key":{"_0":1}}]"#
        #expect(try JSONDecoder().decode([VoiceCommand].self, from: Data(commands.utf8)) == [.send, .switchTo("mac"), .key(.enter)])
        let pad = #"[{"keys":{"_0":[{"modifiers":8,"key":43}]}},{"host":{"_0":{"kind":8,"argument":""}}},{"mando":{"_0":"a"}}]"#
        #expect(try JSONDecoder().decode([PadAction].self, from: Data(pad.utf8)) == [
            .keys([KeyCombo(modifiers: 8, key: 43)]), .host(HostAction(kind: .playPause, argument: "")), .mando(.a),
        ])
    }

    @Test func pluginActionsSurviveSaveAndLoad() throws {
        let command = VoiceCommand.plugin("eco", "eco", args: ["text": "hola"])
        #expect(try JSONDecoder().decode(VoiceCommand.self, from: JSONEncoder().encode(command)) == command)
        let pages = [PadPage(name: "Plugins", buttons: [PadButton(title: "Hola", symbol: "hand.wave",
                                                                  action: .plugin("eco", "eco", args: ["text": "hola"]))])]
        PadStore(storage: storage).pages = pages
        #expect(PadStore(storage: storage).pages == pages)
    }

    @Test func aSpokenPluginCommandRunsAfterTheTextAndIsLogged() async throws {
        let r = runner(registry())
        try await r.perform([.plugin("eco", "eco", args: ["text": "hola"])], text: "antes")
        #expect(board.sent == [.text("antes"), .text("hola")])
        #expect(history.items.first?.command == .plugin("eco", "eco", args: ["text": "hola"]))
        #expect(history.items.first?.state == .sent)
    }

    @Test func theHistorialNamesAPluginCommandByItsPhrase() {
        let plugins = registry()
        let hello = VoiceCommand.plugin("eco", "eco", args: ["text": "hola"])
        let spanish = CommandLexicon(phrases: [:], grammars: [.spanish])
        #expect(hello.phrase(in: spanish, plugins: plugins) == "di hola")
        #expect(hello.phrase(in: CommandLexicon(phrases: [:], grammars: [.english]), plugins: plugins) == "say hello")
        #expect(VoiceCommand.plugin("eco", "otra", args: [:]).phrase(in: spanish, plugins: plugins) == "Eco: otra")
    }

    @Test func aFailingPluginIsLoggedAndTheCommandsAfterItStillRun() async throws {
        let r = runner(registry())
        var reports: [Bool] = []
        try await r.perform([.plugin("eco", "falla", args: [:]), .plugin("eco", "cuelga", args: [:]), .key(.enter)],
                            text: "") { reports.append($1) }
        #expect(board.sent == [.key(.enter)])
        #expect(reports == [false, false, true])
        #expect(history.items.map(\.error) == [nil, String(localized: "No respondió a tiempo"), "sin red"])
    }

    @Test func aPadButtonRunsItsPluginAndLogsOnlyFailures() async throws {
        let plugins = registry()
        let hello = PadButton(title: "Hola", symbol: "hand.wave", action: .plugin("eco", "eco", args: ["text": "hola"]))
        try await PadRunner.run(hello, link: board, runner: runner(plugins), plugins: plugins, history: history)
        #expect(board.sent == [.text("hola")])
        #expect(history.items.isEmpty)
        let broken = PadButton(title: "Falla", symbol: "xmark", action: .plugin("eco", "falla", args: [:]))
        try await PadRunner.run(broken, link: board, runner: runner(plugins), plugins: plugins, history: history)
        #expect(history.items.map(\.error) == ["sin red"])
    }

    @Test func anInactivePluginsPadButtonDoesNothing() async throws {
        let hello = PadButton(title: "Hola", symbol: "hand.wave", action: .plugin("eco", "eco", args: ["text": "hola"]))
        try await PadRunner.run(hello, link: board, runner: runner(registry(active: false)), plugins: registry(active: false), history: history)
        #expect(board.sent.isEmpty)
        #expect(history.items.isEmpty)
        #expect(plugin.handled.isEmpty)
    }
}

/// Hands what it was asked to say, and at which rate, to `said`, and keeps in whose voice.
final class FakeSpeaker: Speaker {
    let said: (String, Double) -> Void
    private(set) var voices: [PluginVoice?] = []
    init(said: @escaping (String, Double) -> Void) { self.said = said }
    func speak(_ text: String, rate: Double, voice: PluginVoice?) {
        voices.append(voice)
        said(text, rate)
    }
}

struct PluginOutputTests {
    @Test func speakStopsDictationBeforeSpeaking() async throws {
        let board = FakeBoard()
        var events: [String] = []
        let speaker = FakeSpeaker { text, _ in events.append(text) }
        let runner = CommandRunner(link: board, board: { (0, []) }, stopDictation: { events.append("stop"); return "" },
                                   history: HistoryStore(file: .temporaryDirectory.appending(path: "PluginOutputTests-\(UUID()).jsonl")),
                                   polish: { $0 }, speaker: speaker)
        var shown: [String] = []
        let outputs = runner.pluginOutputs { shown.append($0) }
        await outputs.speak("son las tres", 1, nil)
        try await outputs.type("hola")
        outputs.show("listo")
        #expect(events == ["stop", "son las tres"])
        #expect(board.sent == [.text("hola")])
        #expect(shown == ["listo"])
    }

    /// A plugin's voice reaches the speaker, in `speak` and in a Llamada's `reply`; none is the settings voice.
    @Test func theVoiceAPluginAsksForReachesTheSpeaker() async {
        let speaker = FakeSpeaker { _, _ in }
        let runner = CommandRunner(link: FakeBoard(), board: { (0, []) }, stopDictation: { "" }, heard: { nil },
                                   history: HistoryStore(file: .temporaryDirectory.appending(path: "PluginOutputTests-\(UUID()).jsonl")),
                                   polish: { $0 }, speaker: speaker)
        let outputs = runner.pluginOutputs { _ in }
        await outputs.speak("Listo", 1, .female(0))
        await outputs.speak("Sofía terminó", 1, nil)
        await outputs.reply("Ya está", .male(1))
        #expect(speaker.voices == [.female(0), nil, .male(1)])
        #expect(outputs.voiceName(.male(1)) == PluginVoice.male(1).name)
    }

    @Test func theLastDictationSkipsVoiceCommands() {
        let history = HistoryStore(file: .temporaryDirectory.appending(path: "PluginOutputTests-\(UUID()).jsonl"))
        let runner = CommandRunner(link: FakeBoard(), board: { (0, []) }, stopDictation: { "" }, history: history, polish: { $0 })
        #expect(runner.pluginOutputs(show: { _ in }).lastDictation() == nil)
        history.record("hola qué tal")
        history.record(.send)
        #expect(runner.pluginOutputs(show: { _ in }).lastDictation() == "hola qué tal")
    }
}

/// A plugin always in a Llamada, which keeps what it is told.
final class FakeCallPlugin: HoldsCalls {
    let id: PluginID = "fakecall"
    let name = "Fake call"
    var call: PluginCall? = PluginCall(title: "Agente", status: "")
    var said: [String] = []
    func activate(context: PluginContext) {}
    func deactivate() {}
    func say(_ text: String) async { said.append(text) }
    func startCall(named name: String) async -> Bool { false }
    func canCall(named name: String) -> Bool { false }
    func setSummarizes(_ on: Bool) {}
    func moreDetail() async {}
    func hangUp() { call = nil }
}

@MainActor
struct CallReplyTests {
    /// The answer waits while the user speaks; what the mic still held goes to the Llamada, then it is said and the mic listens.
    @Test func theAnswerWaitsForTheUserAndKeepsWhatWasHeard() async {
        let plugin = FakeCallPlugin()
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.setActive(plugin.id, true)
        let events = Box<[String]>([]), heard = Box("hola"), checks = Checks()
        let runner = CommandRunner(link: FakeBoard(), board: { (0, []) }, stopDictation: { events.value.append("stop"); return "y una cosa más" },
                                   heard: { checks.count += 1; return heard.value },
                                   history: HistoryStore(file: .temporaryDirectory.appending(path: "CallReplyTests-\(UUID()).jsonl")),
                                   polish: { $0 }, plugins: registry, speaker: FakeSpeaker { text, _ in events.value.append(text) })
        let reply = Task { await runner.replyInCall("respuesta", listen: { events.value.append("listen") }) }
        await checks.started()
        #expect(events.value.isEmpty)
        heard.value = "hola qué tal "
        heard.value = " "
        await reply.value
        #expect(plugin.said == ["y una cosa más"])
        #expect(events.value == ["stop", "respuesta", "listen"])
    }

    /// With the mic off, stopping returns the last dictation, which was already sent: it is not sent again.
    @Test func withTheMicOffNothingIsSentAgain() async {
        let plugin = FakeCallPlugin()
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.setActive(plugin.id, true)
        let runner = CommandRunner(link: FakeBoard(), board: { (0, []) }, stopDictation: { "lo que ya se envió" }, heard: { nil },
                                   history: HistoryStore(file: .temporaryDirectory.appending(path: "CallReplyTests-\(UUID()).jsonl")),
                                   polish: { $0 }, plugins: registry, speaker: FakeSpeaker { _, _ in })
        await runner.replyInCall("respuesta", listen: {})
        #expect(plugin.said.isEmpty)
    }
}
