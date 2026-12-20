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

    }

    var kind: Kind
    var argument: String = ""

    static let maxArgumentBytes = 64
}
