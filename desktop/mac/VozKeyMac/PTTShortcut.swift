import Carbon.HIToolbox
import Foundation

/// The push to talk shortcut (Atajo de push to talk): a key with modifiers, registered as a
/// Carbon hot key, or one side-specific modifier pressed alone, watched with an event monitor.
enum PTTShortcut: Hashable {
    /// Virtual key code and Carbon modifier flags (cmdKey, shiftKey, optionKey, controlKey).
    case keyCombo(keyCode: UInt32, modifiers: UInt32)
    /// Virtual key code of one side of a modifier, such as kVK_RightOption.
    case modifier(keyCode: UInt16)

    static let standard = PTTShortcut.keyCombo(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey))

    enum Rejection: Error, Equatable {
        /// The key types a character, so alone (or with ⇧ only) it would steal typing.
        case needsModifier

        var message: String { "Añade ⌘, ⌃ o ⌥" }
    }

    /// The shortcut for a key pressed with these Carbon modifiers, or why it is refused.
    static func combo(keyCode: UInt16, modifiers: UInt32) -> Result<PTTShortcut, Rejection> {
        let strong = UInt32(cmdKey | controlKey | optionKey)
        if modifiers & strong == 0, !nonTypingKeys.contains(Int(keyCode)) { return .failure(.needsModifier) }
        return .success(.keyCombo(keyCode: UInt32(keyCode), modifiers: modifiers))
    }

    var label: String {
        switch self {
        case .keyCombo(let keyCode, let modifiers):
            let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
                .filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined()
            return symbols + Self.keyName(Int(keyCode))
        case .modifier(let keyCode):
            guard let side = Side.all[keyCode] else { return "Tecla \(keyCode)" }
            return "\(side.symbol) \(side.right ? "derecho" : "izquierdo")"
        }
    }

    /// Keys that type nothing, so they may be a shortcut without ⌘, ⌃ or ⌥.
    static let nonTypingKeys: Set<Int> = Set(functionKeys.keys).union([
        kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_Help,
        kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
    ])

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        kVK_F20: "F20",
    ]

    private static let namedKeys: [Int: String] = functionKeys.merging([
        kVK_Space: "Espacio", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "Esc", kVK_Home: "Inicio", kVK_End: "Fin", kVK_PageUp: "RePág", kVK_PageDown: "AvPág",
        kVK_Help: "Ayuda", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    ]) { a, _ in a }

    private static func keyName(_ keyCode: Int) -> String {
        namedKeys[keyCode] ?? layoutCharacter(UInt16(keyCode)) ?? "Tecla \(keyCode)"
    }

    /// The character the key shows on the current keyboard layout, such as "º" on a Spanish one.
    private static func layoutCharacter(_ keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { raw in
            UCKeyTranslate(raw.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self), keyCode,
                           UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text.uppercased()
    }

    /// One side of a modifier key: its symbol and its device-dependent bit in NSEvent.ModifierFlags.
    struct Side {
        let symbol: String
        let right: Bool
        let mask: UInt

        static let all: [UInt16: Side] = [
            UInt16(kVK_Control): Side(symbol: "⌃", right: false, mask: 0x0001),
            UInt16(kVK_RightControl): Side(symbol: "⌃", right: true, mask: 0x2000),
            UInt16(kVK_Shift): Side(symbol: "⇧", right: false, mask: 0x0002),
            UInt16(kVK_RightShift): Side(symbol: "⇧", right: true, mask: 0x0004),
            UInt16(kVK_Command): Side(symbol: "⌘", right: false, mask: 0x0008),
            UInt16(kVK_RightCommand): Side(symbol: "⌘", right: true, mask: 0x0010),
            UInt16(kVK_Option): Side(symbol: "⌥", right: false, mask: 0x0020),
            UInt16(kVK_RightOption): Side(symbol: "⌥", right: true, mask: 0x0040),
        ]

        /// Whether a flagsChanged event for this key left it down.
        static func isDown(_ keyCode: UInt16, flags: UInt) -> Bool {
            guard let side = all[keyCode] else { return false }
            return flags & side.mask != 0
        }
    }
}

/// Saved as {"keyCode", "modifiers"} or {"modifier"}. The keyCombo shape is the one the old
/// preset picker saved (it also had a "label", now ignored), so a saved preset still loads.
extension PTTShortcut: Codable {
    private enum Keys: String, CodingKey { case keyCode, modifiers, modifier }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        if let key = try c.decodeIfPresent(UInt16.self, forKey: .modifier) {
            self = .modifier(keyCode: key)
        } else {
            self = .keyCombo(keyCode: try c.decode(UInt32.self, forKey: .keyCode),
                             modifiers: try c.decode(UInt32.self, forKey: .modifiers))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .keyCombo(let keyCode, let modifiers):
            try c.encode(keyCode, forKey: .keyCode)
            try c.encode(modifiers, forKey: .modifiers)
        case .modifier(let keyCode):
            try c.encode(keyCode, forKey: .modifier)
        }
    }
}

/// Recording a shortcut from the keys the user presses next. A key press ends it with a
/// combo (or a rejection, or a cancel for Esc); a modifier pressed and released with no other
/// key, and no other modifier held, ends it with that modifier alone.
struct ShortcutRecording {
    enum Outcome: Equatable {
        case recorded(PTTShortcut)
        case rejected(PTTShortcut.Rejection)
        case cancelled
    }

    private var held: Set<UInt16> = []
    private var lone: UInt16?

    mutating func keyDown(_ keyCode: UInt16, modifiers: UInt32) -> Outcome {
        lone = nil
        if keyCode == UInt16(kVK_Escape) { return .cancelled }
        switch PTTShortcut.combo(keyCode: keyCode, modifiers: modifiers) {
        case .success(let shortcut): return .recorded(shortcut)
        case .failure(let rejection): return .rejected(rejection)
        }
    }

    mutating func modifier(_ keyCode: UInt16, down: Bool) -> Outcome? {
        if down {
            lone = held.isEmpty ? keyCode : nil
            held.insert(keyCode)
            return nil
        }
        held.remove(keyCode)
        guard lone == keyCode else { return nil }
        return .recorded(.modifier(keyCode: keyCode))
    }
}

/// Push to talk on a lone modifier (Modificador solo). Hold mode starts once the modifier has
/// been down for `holdDelay` with no other key, and stops on release. Another key while it is
/// down means the user is typing (⌥2 for @): before the start nothing is dictated, after the
/// start dictation stops. Toggle mode counts the press on release, if no other key came.
struct ModifierPress {
    enum Event { case modifierDown, modifierUp, otherKey, timerFired }
    enum Output: Equatable { case start, stop, toggle }

    static let holdDelay: TimeInterval = 0.2

    private enum State { case idle, pending, started, spoiled }
    private var state = State.idle

    mutating func handle(_ event: Event, mode: PTTMode.Kind) -> Output? {
        switch (state, event) {
        case (.idle, .modifierDown):
            state = .pending
        case (.pending, .timerFired) where mode == .hold:
            state = .started
            return .start
        case (.pending, .otherKey):
            state = .spoiled
        case (.started, .otherKey):
            state = .spoiled
            return .stop
        case (.pending, .modifierUp):
            state = .idle
            return mode == .toggle ? .toggle : nil
        case (.started, .modifierUp):
            state = .idle
            return .stop
        case (.spoiled, .modifierUp):
            state = .idle
        default:
            break
        }
        return nil
    }
}
