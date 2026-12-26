import Foundation
import Observation

/// One action of an Atajo, run in order with the others.
enum Paso: Codable, Hashable, Sendable {
    /// Key combinations pressed in one go through the board's keyboard.
    case keys([KeyCombo])
    /// Text typed as written: no post-processing, abbreviations or automatic space.
    case text(String)
    /// The text dictated before the Atajo's phrase. An Atajo without this Paso types it first.
    case dictated
    /// What a pad button does, copied when the Paso was made.
    case pad(PadAction)
    /// A Comando de voz. «cambiar a» sends the Pasos after it to that Ordenador and stays there.
    case command(VoiceCommand)
    /// A pause, capped at `maxWait`.
    case wait(seconds: Double)

    static let maxWait: Double = 10

    var display: String {
        switch self {
        case .keys(let keys): keys.map(\.display).joined(separator: " → ")
        case .text(let text): "«\(text)»"
        case .dictated: String(localized: "texto")
        case .pad(let action): action.summary()
        case .command(let command): command.phrase()
        case .wait(let seconds): String(localized: "esperar \(seconds.formatted()) s")
        }
    }
}

/// A spoken phrase that runs a list of Pasos (⌘A, then Del). `steps` is global; a slot listed
/// in `variants` gets its own list (⌘Q on the Mac, Alt+F4 on the Deck).
struct Shortcut: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var phrase: String
    var steps: [Paso]
    var variants: [UInt8: [Paso]] = [:]
    /// Only while this app is in focus on the active target ("World of Warcraft"); nil or
    /// empty = every app.
    var app: String?
    /// An Atajo de mando: taps this Mando button on the active computer instead of running Pasos.
    var mando: MandoButton?

    var summary: String { mando.map { String(localized: "Mando: \($0.name)") } ?? Self.display(steps) }

    var isAppSpecific: Bool { !(app ?? "").trimmingCharacters(in: .whitespaces).isEmpty }

    func applies(focus: String?) -> Bool {
        !isAppSpecific || FocusProfiles.matches(focus, app ?? "")
    }

    init(phrase: String, steps: [Paso], variants: [UInt8: [Paso]] = [:]) {
        self.phrase = phrase
        self.steps = steps
        self.variants = variants
    }

    init(phrase: String, combo: KeyCombo) {
        self.init(phrase: phrase, steps: [.keys([combo])])
    }

    func steps(for target: UInt8) -> [Paso] { variants[target] ?? steps }

    static func display(_ steps: [Paso]) -> String { steps.map(\.display).joined(separator: " → ") }

    static let defaults: [Shortcut] = [
        Shortcut(phrase: "cerrar app", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Q"))),
        Shortcut(phrase: "copiar", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("C"))),
        Shortcut(phrase: "pegar", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("V"))),
        Shortcut(phrase: "deshacer", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Z"))),
        Shortcut(phrase: "seleccionar todo", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("A"))),
        Shortcut(phrase: "cambiar de app", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Tab"))),
        keyboard,
    ]

    /// «expulsar teclado»: Expulsar, which shows or hides the iPhone's on-screen keyboard when the board is its keyboard.
    static let keyboard = Shortcut(phrase: "expulsar teclado", steps: [.pad(.media(.eject))])
}

/// The user's shortcuts, kept on the phone. The board only runs them.
@Observable
final class ShortcutStore {
    static let shared = ShortcutStore()
    /// v3: Pasos. v2 kept key combinations, with the dictated and fixed text as combos of key 0.
    static let key = StorageKey("VozKeyShortcuts", version: 3, default: Shortcut.defaults)
        .migrating(from: "VozKeyShortcuts.v2", as: [V2].self) { $0.map(\.shortcut) }
    private let storage: any SettingsStorage

    var items: [Shortcut] {
        didSet { storage[Self.key] = items }
    }

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        items = storage[Self.key]
        // Added after the defaults first shipped: once, for stores made before it.
        if !storage[Self.addedKeyboardKey] {
            storage[Self.addedKeyboardKey] = true
            // It was first called «teclado».
            if let old = items.firstIndex(where: { $0.phrase == "teclado" && $0.steps == Shortcut.keyboard.steps }) {
                items[old].phrase = Shortcut.keyboard.phrase
            }
            if !items.contains(where: { $0.phrase == Shortcut.keyboard.phrase }) { items.append(Shortcut.keyboard) }
        }
    }

    static let addedKeyboardKey = StorageKey("VozKeyShortcuts.addedEjectKeyboard", default: false)

    /// The shortcuts for the app in focus; an app's own shortcut comes before a global one
    /// with the same phrase, so it wins.
    func active(focus: String?) -> [Shortcut] { Self.active(items, focus: focus) }

    static func active(_ items: [Shortcut], focus: String?) -> [Shortcut] {
        let usable = items.filter { $0.applies(focus: focus) }
        return usable.filter(\.isAppSpecific) + usable.filter { !$0.isAppSpecific }
    }
}

extension ShortcutStore {
    /// A shortcut as v2 saved it.
    struct V2: Codable {
        var id: UUID
        var phrase: String
        var steps: [KeyCombo]
        var variants: [UInt8: [KeyCombo]]
        var app: String?
        var mando: MandoButton?

        var shortcut: Shortcut {
            var s = Shortcut(phrase: phrase, steps: Self.pasos(steps), variants: variants.mapValues(Self.pasos))
            s.id = id
            s.app = app
            s.mando = mando
            return s
        }

        /// Each run of real keys becomes one Paso, so the board gets the same messages as before.
        static func pasos(_ combos: [KeyCombo]) -> [Paso] {
            var out: [Paso] = []
            for combo in combos {
                if combo.key != 0 {
                    if case .keys(let run) = out.last { out[out.count - 1] = .keys(run + [combo]) } else { out.append(.keys([combo])) }
                } else {
                    out.append(combo.text.map(Paso.text) ?? .dictated)
                }
            }
            return out
        }
    }
}
