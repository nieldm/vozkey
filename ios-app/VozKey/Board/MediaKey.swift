import Foundation

/// A media key the board presses itself, as a Consumer Control report (docs/protocol.md MEDIA): it
/// works on any target, with no desktop client. Expulsar shows or hides the iPhone's on-screen keyboard.
nonisolated enum MediaKey: String, Codable, CaseIterable, Hashable, Sendable {
    case eject, playPause, next, previous, mute, volumeUp, volumeDown

    /// The Consumer page usage.
    var usage: UInt16 {
        switch self {
        case .eject: 0x00B8
        case .playPause: 0x00CD
        case .next: 0x00B5
        case .previous: 0x00B6
        case .mute: 0x00E2
        case .volumeUp: 0x00E9
        case .volumeDown: 0x00EA
        }
    }

    var name: String {
        switch self {
        case .eject: String(localized: "Teclado en pantalla (Expulsar)")
        case .playPause: String(localized: "Reproducir o pausar")
        case .next: String(localized: "Siguiente")
        case .previous: String(localized: "Anterior")
        case .mute: String(localized: "Silenciar")
        case .volumeUp: String(localized: "Subir volumen")
        case .volumeDown: String(localized: "Bajar volumen")
        }
    }

    var symbol: String {
        switch self {
        case .eject: "keyboard"
        case .playPause: "playpause.fill"
        case .next: "forward.fill"
        case .previous: "backward.fill"
        case .mute: "speaker.slash.fill"
        case .volumeUp: "speaker.plus.fill"
        case .volumeDown: "speaker.minus.fill"
        }
    }
}

extension VozKeyProtocol {
    /// MEDIA: `target` a slot 0-7, the USB target or `broadcastTarget` (the active selection).
    static func media(target: UInt8, _ key: MediaKey) -> Data {
        Data([0x10, target, UInt8(key.usage & 0xFF), UInt8(key.usage >> 8)])
    }
}
