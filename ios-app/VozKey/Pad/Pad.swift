import Foundation
import Observation

/// What a pad button does: keys and fixed text through the board's keyboard, an action
/// run by the target's desktop client, a Mando button held down while touched, a Plugin's action,
/// or an Atajo.
enum PadAction: Codable, Hashable, Sendable {
    case keys([KeyCombo])
    case host(HostAction)
    case mando(MandoButton)
    case plugin(PluginID, PluginActionID, args: PluginArgs)
    case shortcut(Shortcut.ID)
    /// A media key the board presses itself (Expulsar shows the iPhone's keyboard).
    case media(MediaKey)

    /// One line for a Paso that copied this action: «⌘Tab», «Play / pausa», «Mando: X».
    func summary(plugins: PluginRegistry = .shared, shortcuts: ShortcutStore = .shared) -> String {
        switch self {
        case .keys(let keys): keys.map(\.display).joined(separator: " → ")
        case .host(let action): action.argument.isEmpty ? action.kind.name : "\(action.kind.name): \(action.argument)"
        case .mando(let button): String(localized: "Mando: \(button.name)")
        case .media(let key): key.name
        case let .plugin(id, action, args):
            "\(plugins.plugin(id)?.name ?? id.rawValue): "
                + ((plugins.plugin(id) as? any ProvidesPadActions)?.padActions.first { $0.action == action && $0.args == args }?.title
                    ?? action.rawValue)
        case .shortcut(let id):
            String(localized: "Atajo: \(shortcuts.items.first { $0.id == id }?.phrase ?? String(localized: "borrado"))")
        }
    }
}

struct PadButton: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var title: String
    var symbol: String
    var action: PadAction
    /// Only shown while this app is in focus (a profile, like a Stream Deck page); nil = always.
    var app: String?

    /// A Botón de mando: held through `MandoRunner` while touched, never run as a tap.
    var isMando: Bool { if case .mando = action { true } else { false } }
    /// The plugin whose action this button runs.
    var plugin: PluginID? { if case .plugin(let id, _, _) = action { id } else { nil } }
    /// A button of a plugin that is off or gone: it stays on the pad, dimmed, and does nothing.
    func pluginIsOff(_ plugins: PluginRegistry = .shared) -> Bool { plugin.map { !plugins.isActive($0) } ?? false }
    var isAppSpecific: Bool { !(app ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    func applies(focus: String?) -> Bool { !isAppSpecific || FocusProfiles.matches(focus, app ?? "") }

    static let defaults: [PadButton] = [
        PadButton(title: String(localized: "Cambiar app"), symbol: "rectangle.on.rectangle",
                  action: .keys([KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Tab"))])),
        PadButton(title: String(localized: "Captura"), symbol: "camera.viewfinder",
                  action: .keys([KeyCombo(modifiers: KeyCombo.gui | KeyCombo.shift, key: HIDKey.code("4"))])),
        PadButton(title: "Enter", symbol: "return", action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))])),
        PadButton(title: String(localized: "Play / pausa"), symbol: "playpause", action: .host(HostAction(kind: .playPause))),
        PadButton(title: String(localized: "Volumen −"), symbol: "speaker.minus", action: .host(HostAction(kind: .volumeDown))),
        PadButton(title: String(localized: "Volumen +"), symbol: "speaker.plus", action: .host(HostAction(kind: .volumeUp))),
    ]
}

/// One swipeable page of the panel.
struct PadPage: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var buttons: [PadButton]
}

@Observable
final class PadStore {
    static let shared = PadStore()
    /// v1 stored one flat list of buttons; it becomes the first page.
    static let key = StorageKey("VozKeyPad", version: 2, default: [PadPage(name: String(localized: "Panel"), buttons: PadButton.defaults)])
        .migrating(from: "VozKeyPad.v1", as: [PadButton].self) { [PadPage(name: String(localized: "Panel"), buttons: $0)] }
    private let storage: any SettingsStorage

    var pages: [PadPage] {
        didSet { storage[Self.key] = pages }
    }

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        pages = storage[Self.key]
    }

    /// One button, found by its ids on every read and write so an edit never lands on another
    /// button when the pages change while it is open; writing nil removes it.
    func button(page: PadPage.ID, id: PadButton.ID) -> PadButton? {
        pages.first { $0.id == page }?.buttons.first { $0.id == id }
    }

    func set(_ button: PadButton?, page: PadPage.ID, id: PadButton.ID) {
        guard let p = pages.firstIndex(where: { $0.id == page }),
              let b = pages[p].buttons.firstIndex(where: { $0.id == id }) else { return }
        if let button {
            if pages[p].buttons[b] != button { pages[p].buttons[b] = button }
        } else {
            pages[p].buttons.remove(at: b)
        }
    }

    /// Every button, the ones of the app in focus first; a button of another app switches to it when touched.
    static func visible(_ items: [PadButton], focus: String?) -> [PadButton] {
        let first = items.filter { $0.isAppSpecific && $0.applies(focus: focus) }
        return first + items.filter { !($0.isAppSpecific && $0.applies(focus: focus)) }
    }

    /// A button that switches to an app seen on the open-apps page.
    static func appButton(_ app: ClientState.App) -> PadButton {
        PadButton(title: app.name, symbol: "macwindow", action: .host(HostAction(kind: .activateApp, argument: app.id)))
    }

    /// A button that switches to one window of an app, found by its exact title (index -1:
    /// the window's place in the list changes, so the client matches the title only).
    static func windowButton(_ app: ClientState.App, title: String) -> PadButton {
        PadButton(title: title.isEmpty ? app.name : title, symbol: HostAction.Kind.focusWindow.symbol,
                  action: .host(HostAction(kind: .focusWindow, argument: "\(app.id)\t-1\t\(title)")))
    }
}

/// Runs a pad button on the active target: keys through the board, host actions via the client,
/// plugin actions through `PluginRegistry`, whose failures go to the Historial and never throw.
enum PadRunner {
    /// The app to switch to before running the button: its own app when another one is in front.
    static func appToSwitch(_ button: PadButton, focus: String?) -> String? {
        guard button.isAppSpecific, !button.applies(focus: focus), let app = button.app else { return nil }
        return app.trimmingCharacters(in: .whitespaces)
    }

    /// Asks the client to bring an open app forward by name and waits until its focus says so;
    /// false when it never does (the app is not open), so the button does nothing.
    static func bringForward(_ app: String, target: UInt8, link: any BoardSender, focus: () -> String?,
                             timeout: Duration = .milliseconds(1500), poll: Duration = .milliseconds(50)) async throws -> Bool {
        try await host(HostAction(kind: .activateApp, argument: app), target: target, link: link)
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if FocusProfiles.matches(focus(), app) { return true }
            try await Task.sleep(for: poll)
        }
        return FocusProfiles.matches(focus(), app)
    }

    /// A plugin's failure goes to the Historial; a button of a plugin that is off does nothing.
    static func run(_ button: PadButton, link: any BoardSender, runner: CommandRunner,
                    plugins: PluginRegistry = .shared, history: HistoryStore = .shared) async throws {
        guard !button.pluginIsOff(plugins) else { return }
        let failure = try await perform(button.action, link: link, runner: runner, plugins: plugins)
        if let failure, case let .plugin(id, action, args) = button.action {
            history.record(.plugin(id, action, args: args), error: failure)
        }
    }

    /// Runs one action; returns why it did nothing. An Atajo runs through `runner`, which logs it.
    static func perform(_ action: PadAction, link: any BoardSender, runner: CommandRunner,
                        plugins: PluginRegistry = .shared, shortcuts: ShortcutStore = .shared) async throws -> String? {
        switch action {
        case .keys(let steps):
            try await press(steps, target: VozKeyProtocol.broadcastTarget, link: link)
        case .host(let action):
            try await host(action, link: link)
        case .mando:
            break // held through MandoRunner while touched
        case .media(let key):
            try await link.send(command: VozKeyProtocol.media(target: VozKeyProtocol.broadcastTarget, key))
            if key == .eject { OnScreenKeyboard.shared.ejected(target: runner.current().active) }
        case let .plugin(id, action, args):
            switch await plugins.perform(id, action, args: args) {
            case .done: break
            case .inactive: return String(localized: "Plugin desactivado")
            case .failed(let reason): return reason
            }
        case .shortcut(let id):
            guard let shortcut = shortcuts.items.first(where: { $0.id == id }) else { return String(localized: "El atajo ya no existe") }
            try await runner.perform([.shortcut(shortcut)], text: "")
        }
        return nil
    }

    /// Runs of keys as one message each, and fixed text typed as written between them.
    static func press(_ steps: [KeyCombo], target: UInt8, link: any BoardSender) async throws {
        var keys: [KeyCombo] = []
        for step in steps {
            guard step.isFixedText else {
                keys.append(step)
                continue
            }
            if !keys.isEmpty { try await link.send(command: VozKeyProtocol.keyCombo(target: target, keys)) }
            keys = []
            if let text = step.text, !text.isEmpty { try await link.send(text: text) }
        }
        if !keys.isEmpty { try await link.send(command: VozKeyProtocol.keyCombo(target: target, keys)) }
    }

    /// A host action for one slot's client, or for each client in the active selection.
    static func host(_ action: HostAction, target: UInt8 = VozKeyProtocol.broadcastTarget, link: any BoardSender) async throws {
        try await link.send(command: VozKeyProtocol.hostAction(target: target, action))
    }
}
