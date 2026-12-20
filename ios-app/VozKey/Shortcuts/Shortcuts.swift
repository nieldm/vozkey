import Foundation
import Observation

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
    /// An Atajo de mando: taps this Mando button on the active computer instead of pressing keys.
    var mando: MandoButton?

    var summary: String { mando.map { String(localized: "Mando: \($0.name)") } ?? Self.display(steps) }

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
