import AppKit
import Carbon.HIToolbox

/// A Tecla con modificadores as a Carbon hot key, with press and release events (needs no permission).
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

    /// False when the system refuses it, usually because another app holds the same combo.
    func register(keyCode: UInt32, modifiers: UInt32) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: OSType(0x564F5A4B), id: 1) // "VOZK"
        return RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}

/// A Modificador solo: feeds key events from every app into ModifierPress. Watching other
/// apps' keys needs the Accessibility permission.
final class ModifierMonitor {
    private var monitors: [Any] = []
    private var press = ModifierPress()
    private var timer: Timer?
    private var key: UInt16?
    private let mode: () -> PTTMode.Kind
    private let output: (ModifierPress.Output) -> Void

    init(mode: @escaping () -> PTTMode.Kind, output: @escaping (ModifierPress.Output) -> Void) {
        self.mode = mode
        self.output = output
    }

    func start(_ key: UInt16) {
        stop()
        self.key = key
        let types: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: types, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: types, handler: { [weak self] event in
            self?.handle(event)
            return event
        }) { monitors.append(local) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        timer?.invalidate()
        press = ModifierPress()
        key = nil
    }

    private func handle(_ event: NSEvent) {
        guard let key else { return }
        switch event.type {
        case .keyDown:
            send(.otherKey)
        case .flagsChanged:
            let down = PTTShortcut.Side.isDown(event.keyCode, flags: event.modifierFlags.rawValue)
            if event.keyCode == key {
                timer?.invalidate()
                if down {
                    timer = Timer.scheduledTimer(withTimeInterval: ModifierPress.holdDelay, repeats: false) { [weak self] _ in
                        MainActor.assumeIsolated { self?.send(.timerFired) }
                    }
                }
                send(down ? .modifierDown : .modifierUp)
            } else if down {
                send(.otherKey)
            }
        default:
            break
        }
    }

    private func send(_ event: ModifierPress.Event) {
        if let out = press.handle(event, mode: mode()) { output(out) }
    }
}

/// Records the next shortcut from the keys pressed while the app is in front.
final class ShortcutRecorder {
    private var monitor: Any?
    private var recording = ShortcutRecording()

    func start(_ done: @escaping (ShortcutRecording.Outcome) -> Void) {
        stop()
        recording = ShortcutRecording()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            guard let self else { return event }
            let outcome = switch event.type {
            case .keyDown: recording.keyDown(event.keyCode, modifiers: Self.carbon(event.modifierFlags))
            default: recording.modifier(event.keyCode, down: PTTShortcut.Side.isDown(event.keyCode, flags: event.modifierFlags.rawValue))
            }
            if let outcome {
                stop()
                done(outcome)
            }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static func carbon(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        [(NSEvent.ModifierFlags.command, cmdKey), (.shift, shiftKey), (.option, optionKey), (.control, controlKey)]
            .filter { flags.contains($0.0) }.reduce(0) { $0 | UInt32($1.1) }
    }
}
