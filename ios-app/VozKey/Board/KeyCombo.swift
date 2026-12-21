import Foundation

/// A key combination as the board sends it: an HID modifier mask and an HID usage code.
/// One step of a shortcut. A real key when `key` is not 0; otherwise text: the dictated text
/// when `text` is nil, or that fixed text ("/w Ana ").
struct KeyCombo: Codable, Hashable, Sendable {
    var modifiers: UInt8
    var key: UInt8
    var text: String? = nil

    static func fixed(_ text: String) -> KeyCombo { KeyCombo(modifiers: 0, key: 0, text: text) }
    var isFixedText: Bool { key == 0 && text != nil }

    static let ctrl: UInt8 = 0x01
    static let shift: UInt8 = 0x02
    static let alt: UInt8 = 0x04
    /// Cmd on a Mac, Super on Linux, Windows key on a PC.
    static let gui: UInt8 = 0x08

    /// Not a key: the step where the dictated text is typed. Never sent to the board as is.
    static let dictatedText = KeyCombo(modifiers: 0, key: 0)
    var isDictatedText: Bool { key == 0 && text == nil }

    /// Modifiers in the order macOS menus show them, then the key: "⌃⌥⇧⌘Q". The step of the
    /// dictated text is "…"; the interface names it (`display` in Features).
    var symbols: String {
        if isDictatedText { return "…" }
        if let text, key == 0 { return "«\(text)»" }
        var s = ""
        if modifiers & Self.ctrl != 0 { s += "⌃" }
        if modifiers & Self.alt != 0 { s += "⌥" }
        if modifiers & Self.shift != 0 { s += "⇧" }
        if modifiers & Self.gui != 0 { s += "⌘" }
        return s + (HIDKey.all.first { $0.code == key }?.label ?? "?")
    }
}

/// The keys a shortcut can press, with their HID usage codes, grouped for the picker.
struct HIDKey: Hashable, Sendable {
    let label: String
    let code: UInt8
    let group: Group

    /// The picker's sections, in order; the interface names them.
    enum Group: CaseIterable, Sendable {
        case editing, navigation, letters, numbers, symbols, function
    }

    static let all: [HIDKey] = {
        var keys: [HIDKey] = [
            HIDKey(label: "Enter", code: 0x28, group: .editing),
            HIDKey(label: "Esc", code: 0x29, group: .editing),
            HIDKey(label: "Backspace ⌫", code: 0x2A, group: .editing),
            HIDKey(label: "Del ⌦", code: 0x4C, group: .editing),
            HIDKey(label: "Tab", code: 0x2B, group: .editing),
            HIDKey(label: "Space", code: 0x2C, group: .editing),
            HIDKey(label: "Insert", code: 0x49, group: .editing),
            HIDKey(label: "→", code: 0x4F, group: .navigation),
            HIDKey(label: "←", code: 0x50, group: .navigation),
            HIDKey(label: "↓", code: 0x51, group: .navigation),
            HIDKey(label: "↑", code: 0x52, group: .navigation),
            HIDKey(label: "Home", code: 0x4A, group: .navigation),
            HIDKey(label: "End", code: 0x4D, group: .navigation),
            HIDKey(label: "PgUp", code: 0x4B, group: .navigation),
            HIDKey(label: "PgDn", code: 0x4E, group: .navigation),
        ]
        for (i, c) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() {
            keys.append(HIDKey(label: String(c), code: 0x04 + UInt8(i), group: .letters))
        }
        for (i, c) in "1234567890".enumerated() {
            keys.append(HIDKey(label: String(c), code: 0x1E + UInt8(i), group: .numbers))
        }
        // US-layout positions: the Mac types whatever its own layout puts on that key.
        for (label, code) in [("-", 0x2D), ("=", 0x2E), ("[", 0x2F), ("]", 0x30), ("\\", 0x31), (";", 0x33),
                              ("'", 0x34), ("`", 0x35), (",", 0x36), (".", 0x37), ("/", 0x38)] as [(String, UInt8)] {
            keys.append(HIDKey(label: label, code: code, group: .symbols))
        }
        for n in 1...12 {
            keys.append(HIDKey(label: "F\(n)", code: 0x39 + UInt8(n), group: .function))
        }
        return keys
    }()

    static func code(_ label: String) -> UInt8 { all.first { $0.label == label }!.code }
}
