#if DEBUG
import Foundation
import Observation

/// A plugin for the Maestro flows, in Debug builds launched with `-VozKeyDemoPlugin`. It says or
/// types a greeting, keeps a test account in its secrets, and has a phrase that clashes with «publicar».
/// With `-VozKeyCallDemo` too, the main screen calls it: it answers each dictation with «Has dicho: …».
@Observable
final class DemoPlugin: VozKeyPlugin, ProvidesVoiceCommands, ProvidesPadActions, ProvidesSettings, HoldsCalls {
    static let greetingKey = StorageKey("greeting", default: "hola")
    let id: PluginID = "demo"
    let name = String(localized: "Plugin de prueba")
    private(set) var context: PluginContext?
    private(set) var connected = false
    private(set) var call: PluginCall?

    var greeting = greetingKey.defaultValue {
        didSet { context?.settings[Self.greetingKey] = greeting }
    }

    let voiceCommands = [
        PluginVoiceCommand(action: "greet", title: String(localized: "Saludar"), spanish: ["saluda"], english: ["greet"]),
        PluginVoiceCommand(action: "greet", args: ["clash": "publicar"], title: String(localized: "Publicar"), spanish: ["publicar"], english: []),
    ]
    let padActions = [PluginPadAction(action: "greet", title: String(localized: "Saludar"), symbol: "hand.wave")]

    func activate(context: PluginContext) {
        self.context = context
        greeting = context.settings[Self.greetingKey]
        connected = (try? context.secrets.read("account")) != nil
    }

    func deactivate() { context = nil }

    func connect() {
        try? context?.secrets.write(Data("demo".utf8), for: "account")
        connected = true
    }

    func startCall() {
        call = PluginCall(title: String(localized: "Agente de prueba"), status: String(localized: "inactivo"),
                          lines: [CallLine(fromUser: false, text: String(localized: "Hola, te escucho."))])
    }

    func say(_ text: String) async {
        call?.lines.append(CallLine(fromUser: true, text: text))
        let answer = String(localized: "Has dicho: \(text)")
        call?.lines.append(CallLine(fromUser: false, text: answer))
        await context?.reply(answer)
    }

    func moreDetail() async {}

    func setSummarizes(_ on: Bool) { call?.summarizes = on }

    func canCall(named name: String) -> Bool { name == "prueba" }

    func startCall(named name: String) async -> Bool {
        guard canCall(named: name) else { return false }
        startCall()
        return true
    }

    func hangUp() { call = nil }

    func handle(_ action: PluginActionID, args: PluginArgs) async throws {
        context?.show(greeting)
        try await context?.type(greeting)
    }
}
#endif
