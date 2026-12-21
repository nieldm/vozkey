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
        let shipped: [any VozKeyPlugin] = [SpokenReplyPlugin()]
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-VozKeyDemoPlugin") { return [DemoPlugin()] + shipped }
        #endif
        return shipped
    }

    let plugins: [any VozKeyPlugin]
    /// Where the plugins' type, speak and show go; the main screen wires it.
    @ObservationIgnored var outputs = PluginOutputs()
    private let store: PluginStore
    private let storage: any SettingsStorage
    private let secrets: (PluginID) -> any SecretStore
    private let timeout: Duration

    init(plugins: [any VozKeyPlugin], store: PluginStore = .shared, storage: any SettingsStorage = UserDefaultsStorage.app,
         secrets: @escaping (PluginID) -> any SecretStore = { KeychainSecretStore(namespace: "plugin.\($0.rawValue)") },
         timeout: Duration = .seconds(5)) {
        precondition(Set(plugins.map(\.id)).count == plugins.count, "Two plugins share an id")
        precondition(plugins.allSatisfy { $0.id.rawValue.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } },
                     "A plugin id has letters, digits and «-» only")
        self.plugins = plugins
        self.store = store
        self.storage = storage
        self.secrets = secrets
        self.timeout = timeout
        for plugin in plugins where store.active.contains(plugin.id) { plugin.activate(context: context(for: plugin.id)) }
    }

    func plugin(_ id: PluginID) -> (any VozKeyPlugin)? { plugins.first { $0.id == id } }

    func isActive(_ id: PluginID) -> Bool { store.active.contains(id) && plugin(id) != nil }

    var activePlugins: [any VozKeyPlugin] { plugins.filter { isActive($0.id) } }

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
        defer { if wasActive { setActive(id, true) } }
        try secrets(id).deleteAll()
    }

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

    static func prefix(_ id: PluginID) -> String { "plugin.\(id.rawValue)." }

    private func context(for id: PluginID) -> PluginContext {
        PluginContext(outputs: { [weak self] in self?.outputs ?? PluginOutputs() },
                      settings: PrefixedStorage(storage, prefix: Self.prefix(id)), secrets: secrets(id))
    }
}
