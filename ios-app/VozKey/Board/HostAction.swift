import Foundation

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
            case .openApp: String(localized: "Abrir app")
            case .runShortcut: String(localized: "Ejecutar atajo o comando")
            case .volumeUp: String(localized: "Subir volumen")
            case .volumeDown: String(localized: "Bajar volumen")
            case .mute: String(localized: "Silenciar")
            case .setVolume: String(localized: "Fijar volumen")
            case .audioOutput: String(localized: "Salida de audio")
            case .playPause: String(localized: "Play / pausa")
            case .next: String(localized: "Siguiente")
            case .previous: String(localized: "Anterior")
            case .openURL: String(localized: "Abrir enlace")
            case .activateApp: String(localized: "Cambiar a app")
            case .focusWindow: String(localized: "Cambiar a ventana")
            case .refresh: String(localized: "Actualizar apps")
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
            case .openApp: (String(localized: "App"), "Safari")
            case .runShortcut: (String(localized: "Atajo (Mac) o comando (Deck)"), String(localized: "Modo concentración"))
            case .setVolume: (String(localized: "Volumen 0–100"), "30")
            case .audioOutput: (String(localized: "Dispositivo"), "AirPods")
            case .openURL: (String(localized: "Enlace"), "steam://rungameid/570")
            case .activateApp: (String(localized: "Identificador de la app"), "com.apple.Safari")
            default: nil
            }
        }
    }

    var kind: Kind
    var argument: String = ""

    static let maxArgumentBytes = 64
}
