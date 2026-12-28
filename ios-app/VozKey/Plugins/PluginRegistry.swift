import Foundation
import Observation

/// Which plugins the user turned on, for the whole app (not per Perfil de foco).
@Observable
final class PluginStore {
    static let shared = PluginStore()
    static let key = StorageKey("plugins.active", default: Set<PluginID>())
    private let storage: any SettingsStorage

    private(set) var active: Set<PluginID> {
        didSet { storage[Self.key] = active }
    }

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        active = storage[Self.key]
    }

    func set(_ id: PluginID, active on: Bool) {
        if on { active.insert(id) } else { active.remove(id) }
    }
}

/// How a plugin action ended. `inactive`: the plugin is off or missing, so nothing ran.
enum PluginOutcome: Equatable, Sendable {
    case done, inactive
    case failed(String)
}

/// The plugins compiled into the app. It turns them on and off, gives each its `PluginContext`,
/// and runs their actions so that an error or a hang never reaches dictation or the board.
@Observable
final class PluginRegistry {
    static let shared = PluginRegistry(plugins: compiledIn)

    /// Every plugin compiled into the app.
    static var compiledIn: [any VozKeyPlugin] {
        var hc = HcPlugin()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-VozKeyHcDemo") { hc = HcPlugin(connector: HcDemoCore.connect) }
        #endif
        let shipped: [any VozKeyPlugin] = [SpokenReplyPlugin(), SpotifyPlugin(), hc]
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-VozKeyDemoPlugin") { return [DemoPlugin()] + shipped }
        #endif
        return shipped
    }

    let plugins: [any VozKeyPlugin]
    /// The phrases the user gave a plugin's commands, by command `key`, in the plugin's settings.
    static let phrasesKey = StorageKey("voiceCommands", default: [String: PluginPhrases]())
    /// Where the plugins' type, speak and show go; the main screen wires it.
    @ObservationIgnored var outputs = PluginOutputs()
    private let store: PluginStore
    private let storage: any SettingsStorage
    private let secrets: (PluginID) -> any SecretStore
    private let timeout: Duration
    private var editedPhrases: [PluginID: [String: PluginPhrases]] = [:]

    init(plugins: [any VozKeyPlugin], store: PluginStore = .shared, storage: any SettingsStorage = UserDefaultsStorage.app,
         secrets: @escaping (PluginID) -> any SecretStore = { KeychainSecretStore(namespace: "plugin.\($0.rawValue)") },
         timeout: Duration = .seconds(5)) {
        precondition(Set(plugins.map(\.id)).count == plugins.count, "Two plugins share an id")
        precondition(plugins.allSatisfy { $0.id.rawValue.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } },
                     "A plugin id has letters, digits and «-» only")
        precondition(plugins.compactMap { $0 as? any ProvidesVoiceCommands }.allSatisfy {
            Set($0.voiceCommands.map(\.key)).count == $0.voiceCommands.count
        }, "Two voice commands of a plugin share an action and arguments")
        self.plugins = plugins
        self.store = store
        self.storage = storage
        self.secrets = secrets
        self.timeout = timeout
        for plugin in plugins { editedPhrases[plugin.id] = settings(plugin.id)[Self.phrasesKey] }
        for plugin in plugins where store.active.contains(plugin.id) { plugin.activate(context: context(for: plugin.id)) }
    }

    func plugin(_ id: PluginID) -> (any VozKeyPlugin)? { plugins.first { $0.id == id } }

    func isActive(_ id: PluginID) -> Bool { store.active.contains(id) && plugin(id) != nil }

    var activePlugins: [any VozKeyPlugin] { plugins.filter { isActive($0.id) } }

    /// Who takes the Llamada of the app itself, the Ayudante's; the main screen wires it.
    var appCall: (any TakesCalls)?

    /// Who holds a Llamada now, if any: every dictation goes to it. A plugin's goes before the app's.
    var activeCall: (any TakesCalls)? {
        activePlugins.lazy.compactMap { $0 as? any HoldsCalls }.first { $0.call != nil } ?? appCall.flatMap { $0.call == nil ? nil : $0 }
    }

    /// Turns a plugin on or off. Doing it twice changes nothing.
    func setActive(_ id: PluginID, _ on: Bool) {
        guard let plugin = plugin(id), on != isActive(id) else { return }
        store.set(id, active: on)
        if on { plugin.activate(context: context(for: id)) } else { plugin.deactivate() }
    }

    /// «Olvidar cuenta»: removes the plugin's settings and secrets. An active plugin starts again without them.
    func forget(_ id: PluginID) throws {
        let wasActive = isActive(id)
        if wasActive { setActive(id, false) }
        storage.removeAll(prefixed: Self.prefix(id))
        editedPhrases[id] = nil
        defer { if wasActive { setActive(id, true) } }
        try secrets(id).deleteAll()
    }

    /// The voice commands of a plugin: the phrases the user gave each, else the plugin's own.
    func voiceCommands(of id: PluginID) -> [PluginVoiceCommand] {
        guard let plugin = plugin(id) as? any ProvidesVoiceCommands else { return [] }
        let edited = editedPhrases[id] ?? [:]
        return plugin.voiceCommands.map { command in
            guard let saved = edited[command.key] else { return command }
            var command = command
            command.spanish = saved.spanish
            command.english = saved.english
            return command
        }
    }

    /// Saves the phrases of `command`, found by its `key`. The plugin's own phrases undo the edit.
    func setPhrases(_ command: PluginVoiceCommand, of id: PluginID) {
        guard let original = (plugin(id) as? any ProvidesVoiceCommands)?.voiceCommands.first(where: { $0.key == command.key })
        else { return }
        var edited = editedPhrases[id] ?? [:]
        let same = command.spanish == original.spanish && command.english == original.english
        edited[command.key] = same ? nil : PluginPhrases(spanish: command.spanish, english: command.english)
        savePhrases(edited, of: id)
    }

    /// The user changed a phrase of the plugin.
    func hasEditedPhrases(_ id: PluginID) -> Bool { !(editedPhrases[id] ?? [:]).isEmpty }

    /// «Restaurar»: the plugin's own phrases again.
    func restorePhrases(of id: PluginID) { savePhrases([:], of: id) }

    /// Runs an action of an active plugin. Its errors come back as `failed`, and so does an
    /// action that takes longer than the timeout, which is then cancelled.
    func perform(_ id: PluginID, _ action: PluginActionID, args: PluginArgs) async -> PluginOutcome {
        guard isActive(id), let plugin = plugin(id) as? any HandlesActions else { return .inactive }
        let timeout = timeout
        return await withCheckedContinuation { continuation in
            var finished = false
            var timer: Task<Void, Never>?
            func finish(_ outcome: PluginOutcome) {
                guard !finished else { return }
                finished = true
                timer?.cancel()
                continuation.resume(returning: outcome)
            }
            let work = Task {
                do {
                    try await plugin.handle(action, args: args)
                    finish(.done)
                } catch {
                    finish(.failed(error.localizedDescription))
                }
            }
            timer = Task {
                guard (try? await Task.sleep(for: timeout)) != nil else { return }
                work.cancel()
                finish(.failed(String(localized: "No respondió a tiempo")))
            }
        }
    }

    /// The first active plugin that takes «dile a» + `words`, with the action to perform.
    func claimDirected(_ words: String) -> (id: PluginID, action: PluginActionID, args: PluginArgs)? {
        for plugin in activePlugins {
            if let claim = (plugin as? any ClaimsDirectedMessages)?.directedAction(words) { return (plugin.id, claim.action, claim.args) }
        }
        return nil
    }

    static func prefix(_ id: PluginID) -> String { "plugin.\(id.rawValue)." }

    private func context(for id: PluginID) -> PluginContext {
        PluginContext(outputs: { [weak self] in self?.outputs ?? PluginOutputs() }, settings: settings(id), secrets: secrets(id))
    }

    private func settings(_ id: PluginID) -> any SettingsStorage { PrefixedStorage(storage, prefix: Self.prefix(id)) }

    private func savePhrases(_ edited: [String: PluginPhrases], of id: PluginID) {
        editedPhrases[id] = edited
        if edited.isEmpty {
            settings(id).set(nil, forKey: Self.phrasesKey.name)
        } else {
            settings(id)[Self.phrasesKey] = edited
        }
    }
}
