import Foundation
import Observation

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
        if isDictatedText { return "texto" }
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

    static let all: [HIDKey] = {
        var keys: [HIDKey] = [
            HIDKey(label: "Enter", code: 0x28, group: "Edición"),
            HIDKey(label: "Esc", code: 0x29, group: "Edición"),
            HIDKey(label: "Backspace ⌫", code: 0x2A, group: "Edición"),
            HIDKey(label: "Del ⌦", code: 0x4C, group: "Edición"),
            HIDKey(label: "Tab", code: 0x2B, group: "Edición"),
            HIDKey(label: "Espacio", code: 0x2C, group: "Edición"),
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

/// A spoken phrase that presses a sequence of key combinations (⌘A, then Del). `steps` is
/// global; a slot listed in `variants` gets its own sequence (⌘Q on the Mac, Alt+F4 on the Deck).
struct Shortcut: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var phrase: String
    var steps: [KeyCombo]
    var variants: [UInt8: [KeyCombo]] = [:]
    /// Only while this app is in focus on the active target ("World of Warcraft"); nil or
    /// empty = every app.
    var app: String?

    static let maxSteps = 8

    var isAppSpecific: Bool { !(app ?? "").trimmingCharacters(in: .whitespaces).isEmpty }

    func applies(focus: String?) -> Bool {
        !isAppSpecific || FocusProfiles.matches(focus, app ?? "")
    }

    init(phrase: String, steps: [KeyCombo], variants: [UInt8: [KeyCombo]] = [:]) {
        self.phrase = phrase
        self.steps = steps
        self.variants = variants
    }

    init(phrase: String, combo: KeyCombo) {
        self.init(phrase: phrase, steps: [combo])
    }

    func steps(for target: UInt8) -> [KeyCombo] { variants[target] ?? steps }

    /// Runs of keys and the dictated-text steps between them, in order. A sequence with no
    /// dictated-text step types the text first, before its keys.
    enum Segment: Equatable { case keys([KeyCombo]), text, fixed(String) }

    static func segments(_ steps: [KeyCombo]) -> [Segment] {
        var out: [Segment] = steps.contains(where: \.isDictatedText) ? [] : [.text]
        var run: [KeyCombo] = []
        for step in steps {
            if step.isDictatedText || step.isFixedText {
                if !run.isEmpty { out.append(.keys(run)); run = [] }
                out.append(step.isDictatedText ? .text : .fixed(step.text ?? ""))
            } else {
                run.append(step)
            }
        }
        if !run.isEmpty { out.append(.keys(run)) }
        return out
    }

    static func display(_ steps: [KeyCombo]) -> String { steps.map(\.display).joined(separator: " → ") }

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
    private let defaults: UserDefaults
    private let key: String

    var items: [Shortcut] {
        didSet { save() }
    }

    init(defaults: UserDefaults = .standard, key: String = "VozKeyShortcuts.v2") { // v2: a sequence of steps per shortcut
        self.defaults = defaults
        self.key = key
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([Shortcut].self, from: data) {
            items = saved
        } else {
            items = Shortcut.defaults
        }
    }

    /// The shortcuts for the app in focus; an app's own shortcut comes before a global one
    /// with the same phrase, so it wins.
    func active(focus: String?) -> [Shortcut] { Self.active(items, focus: focus) }

    static func active(_ items: [Shortcut], focus: String?) -> [Shortcut] {
        let usable = items.filter { $0.applies(focus: focus) }
        return usable.filter(\.isAppSpecific) + usable.filter { !$0.isAppSpecific }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
    }
}
