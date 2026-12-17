import Foundation
import Observation

/// Something the desktop client (Mac app, Deck plugin) does on its own machine.
/// Sent as HOST_ACTION and forwarded by the board to that target's client.
struct HostAction: Codable, Hashable, Sendable {
    enum Kind: UInt8, Codable, CaseIterable, Sendable {
        case openApp = 1, runShortcut, volumeUp, volumeDown, mute, setVolume, audioOutput,
             playPause, next, previous, openURL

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

@Observable
final class PadStore {
    static let shared = PadStore()
    private let defaults: UserDefaults
    private let key: String

    var items: [PadButton] {
        didSet { save() }
    }

    init(defaults: UserDefaults = .standard, key: String = "VozKeyPad.v1") {
        self.defaults = defaults
        self.key = key
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([PadButton].self, from: data) {
            items = saved
        } else {
            items = PadButton.defaults
        }
    }

    /// The buttons for the app in focus: that app's own page first, then the general ones.
    static func visible(_ items: [PadButton], focus: String?) -> [PadButton] {
        let usable = items.filter { $0.applies(focus: focus) }
        return usable.filter(\.isAppSpecific) + usable.filter { !$0.isAppSpecific }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: key) }
    }
}
