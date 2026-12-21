import Foundation
import Testing
@testable import VozKey

/// A plugin that only proves the paths: «eco» types its `text` argument, «falla» throws and «cuelga» never ends.
final class EchoPlugin: VozKeyPlugin, ProvidesVoiceCommands, ProvidesPadActions {
    struct Failure: LocalizedError {
        var errorDescription: String? { "sin red" }
    }

    let id: PluginID
    let name = "Eco"
    var context: PluginContext?
    var activations = 0
    var handled: [PluginActionID] = []
    var voiceCommands = [PluginVoiceCommand(action: "eco", args: ["text": "hola"], title: "Hola", spanish: ["di hola"], english: ["say hello"])]
    var padActions = [PluginPadAction(action: "eco", args: ["text": "hola"], title: "Hola", symbol: "hand.wave")]

    init(id: PluginID = "eco") { self.id = id }

    func activate(context: PluginContext) {
        self.context = context
        activations += 1
    }

    func deactivate() { context = nil }

    func handle(_ action: PluginActionID, args: PluginArgs) async throws {
        handled.append(action)
        switch action {
        case "falla": throw Failure()
        case "cuelga": try await Task.sleep(for: .seconds(60))
        default: try await context?.type(args["text"] ?? "")
        }
    }
}

struct PluginTests {
    let storage = InMemoryStorage()
    let secrets = InMemorySecretStore()
    let plugin = EchoPlugin()

    func registry(timeout: Duration = .seconds(5)) -> PluginRegistry {
        PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                       secrets: { [secrets] _ in secrets }, timeout: timeout)
    }

    @Test func aPluginTurnedOnStaysOnAndStartsWithTheApp() {
        let first = registry()
        #expect(!first.isActive("eco"))
        first.setActive("eco", true)
        first.setActive("eco", true)
        #expect(plugin.activations == 1)
        let next = registry()
        #expect(next.isActive("eco"))
        #expect(plugin.activations == 2)
    }

    @Test func anInactivePluginRunsNothing() async {
        let r = registry()
        #expect(await r.perform("eco", "eco", args: [:]) == .inactive)
        #expect(await r.perform("otro", "eco", args: [:]) == .inactive)
        #expect(plugin.handled.isEmpty)
    }

    @Test func outputsGoWhereTheAppWiresThemAtTheTimeOfTheCall() async {
        let r = registry()
        r.setActive("eco", true)
        var typed: [String] = []
        r.outputs.type = { typed.append($0) }
        #expect(await r.perform("eco", "eco", args: ["text": "hola"]) == .done)
        #expect(typed == ["hola"])
    }

    @Test func errorsAndHangsComeBackAsFailures() async {
        let r = registry(timeout: .milliseconds(100))
        r.setActive("eco", true)
        #expect(await r.perform("eco", "falla", args: [:]) == .failed("sin red"))
        let start = ContinuousClock.now
        let hang = await r.perform("eco", "cuelga", args: [:])
        #expect(hang == .failed(String(localized: "No respondió a tiempo")))
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test func settingsLiveUnderThePluginsPrefixAndForgetClearsOnlyThem() throws {
        let r = registry()
        r.setActive("eco", true)
        let key = StorageKey("cuenta", default: "")
        plugin.context?.settings[key] = "daniel"
        try plugin.context?.secrets.write(Data("token".utf8), for: "token")
        storage[StorageKey("plugins.active.other", default: "")] = "x"
        #expect(storage.object(forKey: "plugin.eco.cuenta") as? String == "daniel")

        try r.forget("eco")
        #expect(storage.object(forKey: "plugin.eco.cuenta") == nil)
        #expect(try secrets.read("token") == nil)
        #expect(storage.object(forKey: "plugins.active.other") as? String == "x")
        #expect(r.isActive("eco"))
        #expect(plugin.context?.settings[key] == "")
    }

    @Test func idsAreSavedAsPlainStrings() throws {
        let json = try JSONEncoder().encode([PluginID("eco")])
        #expect(String(decoding: json, as: UTF8.self) == #"["eco"]"#)
        PluginStore(storage: storage).set("eco", active: true)
        #expect(storage.object(forKey: "plugins.active") as? [String] == ["eco"])
    }
}
