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

    /// Modifiers in the order macOS menus show them, then the key: "⌃⌥⇧⌘Q".
    var display: String {
        if isDictatedText { return String(localized: "texto") }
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
    let group: String

    static let groups = ["Edición", "Navegación", "Letras", "Números", "Función"]

    static func localizedGroup(_ group: String) -> String {
        switch group {
        case "Edición": String(localized: "Edición")
        case "Navegación": String(localized: "Navegación")
        case "Letras": String(localized: "Letras")
        case "Números": String(localized: "Números")
        case "Función": String(localized: "Función")
        default: group
        }
    }

    static let all: [HIDKey] = {
        var keys: [HIDKey] = [
            HIDKey(label: "Enter", code: 0x28, group: "Edición"),
            HIDKey(label: "Esc", code: 0x29, group: "Edición"),
            HIDKey(label: "Backspace ⌫", code: 0x2A, group: "Edición"),
            HIDKey(label: "Del ⌦", code: 0x4C, group: "Edición"),
            HIDKey(label: "Tab", code: 0x2B, group: "Edición"),
            HIDKey(label: String(localized: "Espacio"), code: 0x2C, group: "Edición"),
            HIDKey(label: "Insert", code: 0x49, group: "Edición"),
            HIDKey(label: "→", code: 0x4F, group: "Navegación"),
            HIDKey(label: "←", code: 0x50, group: "Navegación"),
            HIDKey(label: "↓", code: 0x51, group: "Navegación"),
            HIDKey(label: "↑", code: 0x52, group: "Navegación"),
            HIDKey(label: "Home", code: 0x4A, group: "Navegación"),
            HIDKey(label: "End", code: 0x4D, group: "Navegación"),
            HIDKey(label: "PgUp", code: 0x4B, group: "Navegación"),
            HIDKey(label: "PgDn", code: 0x4E, group: "Navegación"),
        ]
        for (i, c) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() {
            keys.append(HIDKey(label: String(c), code: 0x04 + UInt8(i), group: "Letras"))
        }
        for (i, c) in "1234567890".enumerated() {
            keys.append(HIDKey(label: String(c), code: 0x1E + UInt8(i), group: "Números"))
        }
        for n in 1...12 {
            keys.append(HIDKey(label: "F\(n)", code: 0x39 + UInt8(n), group: "Función"))
        }
        return keys
    }()

    static func code(_ label: String) -> UInt8 { all.first { $0.label == label }!.code }
}
