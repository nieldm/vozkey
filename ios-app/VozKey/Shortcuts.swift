import Foundation
import Observation

/// A key combination as the board sends it: an HID modifier mask and an HID usage code.
struct KeyCombo: Codable, Hashable, Sendable {
    var modifiers: UInt8
    var key: UInt8

    static let ctrl: UInt8 = 0x01
    static let shift: UInt8 = 0x02
    static let alt: UInt8 = 0x04
    /// Cmd on a Mac, Super on Linux, Windows key on a PC.
    static let gui: UInt8 = 0x08

    /// Modifiers in the order macOS menus show them, then the key: "⌃⌥⇧⌘Q".
    var display: String {
        var s = ""
        if modifiers & Self.ctrl != 0 { s += "⌃" }
        if modifiers & Self.alt != 0 { s += "⌥" }
        if modifiers & Self.shift != 0 { s += "⇧" }
        if modifiers & Self.gui != 0 { s += "⌘" }
        return s + (HIDKey.all.first { $0.code == key }?.label ?? "?")
    }
}

/// The keys a shortcut can press, with their HID usage codes.
struct HIDKey: Hashable, Sendable {
    let label: String
    let code: UInt8

    static let all: [HIDKey] = {
        var keys: [HIDKey] = []
        for (i, c) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() {
            keys.append(HIDKey(label: String(c), code: 0x04 + UInt8(i)))
        }
        for (i, c) in "1234567890".enumerated() {
            keys.append(HIDKey(label: String(c), code: 0x1E + UInt8(i)))
        }
        keys += [
            HIDKey(label: "Intro", code: 0x28), HIDKey(label: "Esc", code: 0x29),
            HIDKey(label: "Retroceso", code: 0x2A), HIDKey(label: "Tab", code: 0x2B),
            HIDKey(label: "Espacio", code: 0x2C), HIDKey(label: "Supr", code: 0x4C),
            HIDKey(label: "→", code: 0x4F), HIDKey(label: "←", code: 0x50),
            HIDKey(label: "↓", code: 0x51), HIDKey(label: "↑", code: 0x52),
        ]
        for n in 1...12 {
            keys.append(HIDKey(label: "F\(n)", code: 0x39 + UInt8(n)))
        }
        return keys
    }()

    static func code(_ label: String) -> UInt8 { all.first { $0.label == label }!.code }
}

/// A spoken phrase that presses a key combination. `combo` is global; a slot listed in
/// `variants` gets its own combination instead (Cmd+Q on the Mac, Alt+F4 on the Deck).
struct Shortcut: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var phrase: String
    var combo: KeyCombo
    var variants: [UInt8: KeyCombo] = [:]

    func combo(for target: UInt8) -> KeyCombo { variants[target] ?? combo }

    static let defaults: [Shortcut] = [
        Shortcut(phrase: "cerrar app", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Q"))),
        Shortcut(phrase: "copiar", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("C"))),
        Shortcut(phrase: "pegar", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("V"))),
        Shortcut(phrase: "deshacer", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Z"))),
        Shortcut(phrase: "seleccionar todo", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("A"))),
        Shortcut(phrase: "cambiar de app", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Tab"))),
    ]
}

/// The user's shortcuts, kept on the phone as JSON in UserDefaults. The board only runs them.
@Observable
final class ShortcutStore {
    static let shared = ShortcutStore()
    private static let key = "VozKeyShortcuts"

    var items: [Shortcut] {
        didSet { save() }
    }

    init(defaults: UserDefaults = .standard) {
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Shortcut].self, from: data) {
            items = saved
        } else {
            items = Shortcut.defaults
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
