import Carbon.HIToolbox
import Foundation

/// A global shortcut with press and release events (Carbon hot keys need no permission).
struct HotkeyChoice: Codable, Hashable, Identifiable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String
    var id: String { label }

    static let presets: [HotkeyChoice] = [
        HotkeyChoice(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥Espacio"),
        HotkeyChoice(keyCode: UInt32(kVK_F13), modifiers: 0, label: "F13"),
        HotkeyChoice(keyCode: UInt32(kVK_F5), modifiers: UInt32(optionKey), label: "⌥F5"),
        HotkeyChoice(keyCode: UInt32(kVK_ANSI_Grave), modifiers: UInt32(optionKey), label: "⌥º"),
    ]
}

final class Hotkey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let onChange: (Bool) -> Void

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, user in
            guard let event, let user else { return noErr }
            let hotkey = Unmanaged<Hotkey>.fromOpaque(user).takeUnretainedValue()
            hotkey.onChange(GetEventKind(event) == UInt32(kEventHotKeyPressed))
            return noErr
        }, types.count, &types, me, &handler)
    }

    func register(_ choice: HotkeyChoice) {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        let id = EventHotKeyID(signature: OSType(0x564F5A4B), id: 1) // "VOZK"
        RegisterEventHotKey(choice.keyCode, choice.modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }
}
