import Foundation

/// A Plugin's id: unique in the app and stable across versions, since it names the plugin's
/// saved data («plugin.<id>.»). Letters, digits and «-» only.
struct PluginID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(stringLiteral value: String) { rawValue = value }
}

/// One thing a plugin does («next», «play»), named by the plugin.
struct PluginActionID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(stringLiteral value: String) { rawValue = value }
}

/// What a plugin action receives besides its id, saved with the Comando de voz or the pad button.
typealias PluginArgs = [String: String]

/// A module compiled into the app that adds Comandos de voz, pad buttons, settings or spoken
/// answers. It adopts only the capabilities it needs: `ProvidesVoiceCommands`, `ProvidesPadActions`,
/// `ProvidesSettings` and `HandlesActions`. It never sees the board: `PluginContext` is its only way out.
protocol VozKeyPlugin: AnyObject {
    var id: PluginID { get }
    var name: String { get }
    /// The user turned it on, or the app started with it on.
    func activate(context: PluginContext)
    /// The user turned it off. Its saved data stays until «Olvidar cuenta».
    func deactivate()
}

/// Runs the plugin's actions, from a Comando de voz or a pad button.
protocol HandlesActions: VozKeyPlugin {
    func handle(_ action: PluginActionID, args: PluginArgs) async throws
}

/// The spoken phrases of one plugin action, per `CommandLexicon` grammar.
struct PluginVoiceCommand: Hashable, Sendable {
    var action: PluginActionID
    var args: PluginArgs = [:]
    var spanish: [String]
    var english: [String]
}

protocol ProvidesVoiceCommands: HandlesActions {
    var voiceCommands: [PluginVoiceCommand] { get }
}

/// A pad button the plugin offers.
struct PluginPadAction: Hashable, Sendable {
    var action: PluginActionID
    var args: PluginArgs = [:]
    var title: String
    var symbol: String
}

protocol ProvidesPadActions: HandlesActions {
    var padActions: [PluginPadAction] { get }
}

/// What a plugin may do outside itself: type, speak and show, and keep its own settings and
/// secrets. Each output goes to what the app wired in `PluginRegistry.outputs` at the time of the call.
struct PluginContext {
    let outputs: () -> PluginOutputs
    /// Settings under «plugin.<id>.».
    let settings: any SettingsStorage
    /// Secrets in the Keychain namespace «plugin.<id>».
    let secrets: any SecretStore

    /// Types `text` on the active target as written.
    func type(_ text: String) async throws { try await outputs().type(text) }
    /// Says `text` aloud. Dictation stops first.
    func speak(_ text: String) async { await outputs().speak(text) }
    /// Shows `text` on the status line of the main screen.
    func show(_ text: String) { outputs().show(text) }
}

/// The app's side of `PluginContext`. Until the main screen wires it, outputs go nowhere.
struct PluginOutputs {
    var type: (String) async throws -> Void = { _ in }
    var speak: (String) async -> Void = { _ in }
    var show: (String) -> Void = { _ in }
}
