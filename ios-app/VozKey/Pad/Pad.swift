import Foundation
import Observation

/// Something the desktop client (Mac app, Deck plugin) does on its own machine.
/// Sent as HOST_ACTION and forwarded by the board to that target's client.
struct HostAction: Codable, Hashable, Sendable {
    enum Kind: UInt8, Codable, CaseIterable, Sendable {
        case openApp = 1, runShortcut, volumeUp, volumeDown, mute, setVolume, audioOutput,
             playPause, next, previous, openURL, activateApp, focusWindow, refresh

        /// Kinds a user picks in the button editor; the rest come from the open-apps page.
        static let editable: [Kind] = [.openApp, .runShortcut, .volumeUp, .volumeDown, .mute, .setVolume,
                                       .audioOutput, .playPause, .next, .previous, .openURL]

        var name: String {
            switch self {
            case .openApp: "Abrir app"
            case .runShortcut: "Ejecutar atajo o comando"
            case .volumeUp: "Subir volumen"
            case .volumeDown: "Bajar volumen"
            case .mute: "Silenciar"
            case .setVolume: "Fijar volumen"
            case .audioOutput: "Salida de audio"
            case .playPause: "Play / pausa"
            case .next: "Siguiente"
            case .previous: "Anterior"
            case .openURL: "Abrir enlace"
            case .activateApp: "Cambiar a app"
            case .focusWindow: "Cambiar a ventana"
            case .refresh: "Actualizar apps"
            }
        }

        var symbol: String {
            switch self {
            case .openApp: "app"
            case .runShortcut: "terminal"
            case .volumeUp: "speaker.plus"
            case .volumeDown: "speaker.minus"
            case .mute: "speaker.slash"
            case .setVolume: "speaker.wave.2"
            case .audioOutput: "headphones"
            case .playPause: "playpause"
            case .next: "forward"
            case .previous: "backward"
            case .openURL: "link"
            case .activateApp: "macwindow"
            case .focusWindow: "macwindow.on.rectangle"
            case .refresh: "arrow.clockwise"
            }
        }

        /// What the argument means, or nil when the action takes none.
        var argument: (label: String, example: String)? {
            switch self {
            case .openApp: ("App", "Safari")
            case .runShortcut: ("Atajo (Mac) o comando (Deck)", "Modo concentración")
            case .setVolume: ("Volumen 0–100", "30")
            case .audioOutput: ("Dispositivo", "AirPods")
            case .openURL: ("Enlace", "steam://rungameid/570")
            case .activateApp: ("Identificador de la app", "com.apple.Safari")
            default: nil
            }
        }
    }

    var kind: Kind
    var argument: String = ""

    static let maxArgumentBytes = 64
}

/// What a pad button does: keys and fixed text through the board's keyboard, or an action
/// run by the target's desktop client.
enum PadAction: Codable, Hashable, Sendable {
    case keys([KeyCombo])
    case host(HostAction)
}

struct PadButton: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var title: String
    var symbol: String
    var action: PadAction
    /// Only shown while this app is in focus (a profile, like a Stream Deck page); nil = always.
    var app: String?

    var isAppSpecific: Bool { !(app ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    func applies(focus: String?) -> Bool { !isAppSpecific || FocusProfiles.matches(focus, app ?? "") }

    static let defaults: [PadButton] = [
        PadButton(title: "Cambiar app", symbol: "rectangle.on.rectangle",
                  action: .keys([KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Tab"))])),
        PadButton(title: "Captura", symbol: "camera.viewfinder",
                  action: .keys([KeyCombo(modifiers: KeyCombo.gui | KeyCombo.shift, key: HIDKey.code("4"))])),
        PadButton(title: "Enter", symbol: "return", action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))])),
        PadButton(title: "Play / pausa", symbol: "playpause", action: .host(HostAction(kind: .playPause))),
        PadButton(title: "Volumen −", symbol: "speaker.minus", action: .host(HostAction(kind: .volumeDown))),
        PadButton(title: "Volumen +", symbol: "speaker.plus", action: .host(HostAction(kind: .volumeUp))),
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
    private let defaults: UserDefaults
    private let key: String
    /// v1 stored one flat list of buttons; it becomes the first page.
    static let legacyKey = "VozKeyPad.v1"

    var pages: [PadPage] {
        didSet { save() }
    }

    init(defaults: UserDefaults = .standard, key: String = "VozKeyPad.v2") {
        self.defaults = defaults
        self.key = key
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([PadPage].self, from: data) {
            pages = saved
        } else if let data = defaults.data(forKey: Self.legacyKey),
                  let buttons = try? JSONDecoder().decode([PadButton].self, from: data) {
            pages = [PadPage(name: "Panel", buttons: buttons)]
        } else {
            pages = [PadPage(name: "Panel", buttons: PadButton.defaults)]
        }
    }

    /// The buttons for the app in focus: that app's own buttons first, then the general ones.
    static func visible(_ items: [PadButton], focus: String?) -> [PadButton] {
        let usable = items.filter { $0.applies(focus: focus) }
        return usable.filter(\.isAppSpecific) + usable.filter { !$0.isAppSpecific }
    }

    /// A button that switches to an app seen on the open-apps page.
    static func appButton(_ app: ClientState.App) -> PadButton {
        PadButton(title: app.name, symbol: "macwindow", action: .host(HostAction(kind: .activateApp, argument: app.id)))
    }

    private func save() {
        if let data = try? JSONEncoder().encode(pages) { defaults.set(data, forKey: key) }
    }
}

/// The game-pad controls around the mic on the main screen. Each one runs a pad button.
enum QuickSlot: String, Codable, CaseIterable, Sendable {
    case up, down, left, right, a, b

    var name: String {
        switch self {
        case .up: "Arriba"
        case .down: "Abajo"
        case .left: "Izquierda"
        case .right: "Derecha"
        case .a: "A"
        case .b: "B"
        }
    }

    var defaultButton: PadButton {
        func key(_ title: String, _ symbol: String, _ label: String) -> PadButton {
            PadButton(title: title, symbol: symbol, action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code(label))]))
        }
        return switch self {
        case .up: key("↑", "arrow.up", "↑")
        case .down: key("↓", "arrow.down", "↓")
        case .left: key("←", "arrow.left", "←")
        case .right: key("→", "arrow.right", "→")
        case .a: key("Enter", "return", "Enter")
        case .b: key("Esc", "escape", "Esc")
        }
    }
}

/// A named set of quick-control assignments; a slot not set uses its default.
struct QuickLayout: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var assigned: [QuickSlot: PadButton] = [:]
}

/// The quick-control layouts and which one the main screen uses.
@Observable
final class QuickControls {
    static let shared = QuickControls()
    static let legacyKey = "VozKeyQuick.v1"
    private let defaults: UserDefaults
    private let key: String

    private struct Saved: Codable {
        var layouts: [QuickLayout]
        var activeID: UUID
    }

    private var saved: Saved {
        didSet {
            if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: key) }
        }
    }

    init(defaults: UserDefaults = .standard, key: String = "VozKeyQuick.v2") {
        self.defaults = defaults
        self.key = key
        if let data = defaults.data(forKey: key), let s = try? JSONDecoder().decode(Saved.self, from: data), !s.layouts.isEmpty {
            saved = s
        } else {
            let old = defaults.data(forKey: Self.legacyKey).flatMap { try? JSONDecoder().decode([QuickSlot: PadButton].self, from: $0) }
            let first = QuickLayout(name: "Principal", assigned: old ?? [:])
            saved = Saved(layouts: [first], activeID: first.id)
        }
    }

    var layouts: [QuickLayout] { saved.layouts }
    var active: QuickLayout { saved.layouts.first { $0.id == saved.activeID } ?? saved.layouts[0] }
    private var activeIndex: Int { saved.layouts.firstIndex { $0.id == active.id }! }

    func button(_ slot: QuickSlot) -> PadButton { active.assigned[slot] ?? slot.defaultButton }
    func isDefault(_ slot: QuickSlot) -> Bool { active.assigned[slot] == nil }
    func assign(_ button: PadButton?, to slot: QuickSlot) { saved.layouts[activeIndex].assigned[slot] = button }

    func select(_ id: QuickLayout.ID) {
        if saved.layouts.contains(where: { $0.id == id }) { saved.activeID = id }
    }

    func add(name: String) { insert(QuickLayout(name: name)) }
    func duplicateActive() { insert(QuickLayout(name: "\(active.name) (copia)", assigned: active.assigned)) }

    func rename(_ id: QuickLayout.ID, to name: String) {
        if let i = saved.layouts.firstIndex(where: { $0.id == id }) { saved.layouts[i].name = name }
    }

    func delete(_ id: QuickLayout.ID) {
        guard saved.layouts.count > 1 else { return }
        saved.layouts.removeAll { $0.id == id }
        if !saved.layouts.contains(where: { $0.id == saved.activeID }) { saved.activeID = saved.layouts[0].id }
    }

    func cycle() { saved.activeID = saved.layouts[(activeIndex + 1) % saved.layouts.count].id }

    private func insert(_ layout: QuickLayout) {
        saved = Saved(layouts: saved.layouts + [layout], activeID: layout.id)
    }
}

/// Runs a pad button on the active target: keys through the board, host actions via the client.
enum PadRunner {
    static func run(_ button: PadButton, link: VozKeyLink) async throws {
        switch button.action {
        case .keys(let steps):
            for segment in Shortcut.segments(steps) {
                switch segment {
                case .text: break
                case .fixed(let text):
                    if !text.isEmpty { try await link.send(text: text) }
                case .keys(let keys):
                    try await link.send(command: VozKeyProtocol.keyCombo(target: VozKeyProtocol.broadcastTarget, keys))
                }
            }
        case .host(let action):
            try await link.send(command: VozKeyProtocol.hostAction(target: VozKeyProtocol.broadcastTarget, action))
        }
    }
}
