import Foundation
import Observation

/// What a pad button does: keys and fixed text through the board's keyboard, an action
/// run by the target's desktop client, or a Mando button held down while touched.
enum PadAction: Codable, Hashable, Sendable {
    case keys([KeyCombo])
    case host(HostAction)
    case mando(MandoButton)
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
            pages = [PadPage(name: String(localized: "Panel"), buttons: buttons)]
        } else {
            pages = [PadPage(name: String(localized: "Panel"), buttons: PadButton.defaults)]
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

    /// A button that switches to one window of an app, found by its exact title (index -1:
    /// the window's place in the list changes, so the client matches the title only).
    static func windowButton(_ app: ClientState.App, title: String) -> PadButton {
        PadButton(title: title.isEmpty ? app.name : title, symbol: HostAction.Kind.focusWindow.symbol,
                  action: .host(HostAction(kind: .focusWindow, argument: "\(app.id)\t-1\t\(title)")))
    }

    private func save() {
        if let data = try? JSONEncoder().encode(pages) { defaults.set(data, forKey: key) }
    }
}

/// Runs a pad button on the active target: keys through the board, host actions via the client.
enum PadRunner {
    static func run(_ button: PadButton, link: any BoardSender) async throws {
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
            try await host(action, link: link)
        case .mando:
            break // held through MandoRunner while touched
        }
    }

    /// A host action for one slot's client, or for each client in the active selection.
    static func host(_ action: HostAction, target: UInt8 = VozKeyProtocol.broadcastTarget, link: any BoardSender) async throws {
        try await link.send(command: VozKeyProtocol.hostAction(target: target, action))
    }
}
