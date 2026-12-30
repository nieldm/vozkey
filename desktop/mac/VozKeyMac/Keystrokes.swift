import ApplicationServices
import Carbon.HIToolbox

/// What the Mac por la red types: text as Unicode, with no keyboard layout in between, or one
/// key with its modifiers.
enum Keystroke: Equatable {
    case text(String)
    case key(CGKeyCode, CGEventFlags)

    static let enter = Keystroke.key(CGKeyCode(kVK_Return), [])

    /// Text as typed: each line break is a Return, so every app gets a new line.
    static func typing(_ text: String) -> [Keystroke] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.enumerated().flatMap { i, line in
            (i == 0 ? [] : [enter]) + (line.isEmpty ? [] : [.text(String(line))])
        }
    }

    /// The HID modifier mask of KEY_COMBO (docs/protocol.md): left and right of each count the same.
    static func flags(hid mask: UInt8) -> CGEventFlags {
        var flags: CGEventFlags = []
        if mask & 0x11 != 0 { flags.insert(.maskControl) }
        if mask & 0x22 != 0 { flags.insert(.maskShift) }
        if mask & 0x44 != 0 { flags.insert(.maskAlternate) }
        if mask & 0x88 != 0 { flags.insert(.maskCommand) }
        return flags
    }

    /// The Mac's virtual key for a HID usage, for the keys the iPhone's picker offers (`HIDKey`).
    static func keyCode(hid usage: UInt8) -> CGKeyCode? {
        hidToMac[usage].map(CGKeyCode.init)
    }

    private static let hidToMac: [UInt8: Int] = {
        var map: [UInt8: Int] = [
            0x28: kVK_Return, 0x29: kVK_Escape, 0x2A: kVK_Delete, 0x2B: kVK_Tab, 0x2C: kVK_Space,
            0x2D: kVK_ANSI_Minus, 0x2E: kVK_ANSI_Equal, 0x2F: kVK_ANSI_LeftBracket, 0x30: kVK_ANSI_RightBracket,
            0x31: kVK_ANSI_Backslash, 0x33: kVK_ANSI_Semicolon, 0x34: kVK_ANSI_Quote, 0x35: kVK_ANSI_Grave,
            0x36: kVK_ANSI_Comma, 0x37: kVK_ANSI_Period, 0x38: kVK_ANSI_Slash,
            0x49: kVK_Help, 0x4A: kVK_Home, 0x4B: kVK_PageUp, 0x4C: kVK_ForwardDelete, 0x4D: kVK_End,
            0x4E: kVK_PageDown, 0x4F: kVK_RightArrow, 0x50: kVK_LeftArrow, 0x51: kVK_DownArrow, 0x52: kVK_UpArrow,
        ]
        let letters = [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G,
                       kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N,
                       kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U,
                       kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z]
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7,
                      kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0]
        let functions = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                         kVK_F11, kVK_F12]
        for (i, code) in letters.enumerated() { map[0x04 + UInt8(i)] = code }
        for (i, code) in digits.enumerated() { map[0x1E + UInt8(i)] = code }
        for (i, code) in functions.enumerated() { map[0x3A + UInt8(i)] = code }
        return map
    }()
}

/// Where keystrokes go: the system's event stream, or a recorder in tests.
protocol KeySink {
    func post(_ strokes: [Keystroke])
}

/// Posts keystrokes as CGEvents, which needs the Accessibility permission.
struct CGEventKeySink: KeySink {
    /// UTF-16 units one event carries; longer text goes as several.
    private static let unitsPerEvent = 20

    func post(_ strokes: [Keystroke]) {
        let source = CGEventSource(stateID: .hidSystemState)
        for stroke in strokes {
            switch stroke {
            case .text(let text):
                for piece in Self.pieces(text) {
                    let units = Array(piece.utf16)
                    for down in [true, false] {
                        let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                        event?.flags = []
                        event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                        event?.post(tap: .cghidEventTap)
                    }
                    usleep(1000) // some apps drop events that come all at once
                }
            case .key(let code, let flags):
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
                    event?.flags = flags
                    event?.post(tap: .cghidEventTap)
                }
                usleep(1000)
            }
        }
    }

    /// Whole characters, at most `unitsPerEvent` UTF-16 units each.
    private static func pieces(_ text: String) -> [String] {
        var out: [String] = [], current = ""
        for character in text {
            if current.utf16.count + character.utf16.count > unitsPerEvent, !current.isEmpty {
                out.append(current)
                current = ""
            }
            current.append(character)
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}
