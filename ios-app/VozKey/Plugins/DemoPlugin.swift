#if DEBUG
import Foundation
import Observation

/// A plugin for the Maestro flows, in Debug builds launched with `-VozKeyDemoPlugin`. It says or
/// types a greeting, keeps a test account in its secrets, and has a phrase that clashes with «borrar».
@Observable
final class DemoPlugin: VozKeyPlugin, ProvidesVoiceCommands, ProvidesPadActions, ProvidesSettings {
    static let greetingKey = StorageKey("greeting", default: "hola")
    let id: PluginID = "demo"
    let name = String(localized: "Plugin de prueba")
    private(set) var context: PluginContext?
    private(set) var connected = false

    var greeting = greetingKey.defaultValue {
        didSet { context?.settings[Self.greetingKey] = greeting }
    }

    let voiceCommands = [
        PluginVoiceCommand(action: "greet", title: String(localized: "Saludar"), spanish: ["saluda"], english: ["greet"]),
        PluginVoiceCommand(action: "greet", args: ["clash": "borrar"], title: String(localized: "Borrar"), spanish: ["borrar"], english: []),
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

    func handle(_ action: PluginActionID, args: PluginArgs) async throws {
        context?.show(greeting)
        try await context?.type(greeting)
    }
}
#endif
