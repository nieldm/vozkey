import AppKit
import CoreAudio

/// A panel action from the phone, as the board forwards it on `action`: [kind, argument].
struct HostAction: Equatable {
    enum Kind: UInt8 {
        case openApp = 1, runShortcut, volumeUp, volumeDown, mute, setVolume, audioOutput,
             playPause, next, previous, openURL, activateApp, focusWindow, refresh
    }

    let kind: Kind
    let argument: String

    init?(_ data: Data) {
        guard let raw = data.first, let kind = Kind(rawValue: raw) else { return nil }
        self.kind = kind
        argument = String(decoding: data.dropFirst(), as: UTF8.self)
    }
}

/// Runs panel actions on this Mac. Returns a short error for the menu, or nil.
enum HostActions {
    static func run(_ action: HostAction) -> String? {
        let arg = action.argument.trimmingCharacters(in: .whitespaces)
        switch action.kind {
        case .openApp:
            return launch("/usr/bin/open", ["-a", arg])
        case .runShortcut:
            return launch("/usr/bin/shortcuts", ["run", arg])
        case .openURL:
            guard let url = URL(string: arg) else { return "Enlace no válido: \(arg)" }
            NSWorkspace.shared.open(url)
            return nil
        case .volumeUp:
            return appleScript("set volume output volume ((output volume of (get volume settings)) + 6)")
        case .volumeDown:
            return appleScript("set volume output volume ((output volume of (get volume settings)) - 6)")
        case .mute:
            return appleScript("set volume output muted (not (output muted of (get volume settings)))")
        case .setVolume:
            guard let v = Int(arg), (0...100).contains(v) else { return "Volumen no válido: \(arg)" }
            return appleScript("set volume output volume \(v)")
        case .audioOutput:
            return AudioOutput.select(matching: arg)
        case .playPause:
            return mediaKey(16) // NX_KEYTYPE_PLAY
        case .next:
            return mediaKey(17) // NX_KEYTYPE_NEXT
        case .previous:
            return mediaKey(18) // NX_KEYTYPE_PREVIOUS
        case .activateApp:
            return OpenApps.activate(arg)
        case .focusWindow:
            return OpenApps.focusWindow(action.argument)
        case .refresh:
            return nil // the model answers with the open apps
        }
    }

    private static func launch(_ tool: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        do { try p.run() } catch { return error.localizedDescription }
        return nil
    }

    private static func appleScript(_ source: String) -> String? {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error?[NSAppleScript.errorMessage] as? String
    }

    /// Media keys go through the HID event system, which needs Accessibility permission.
    private static func mediaKey(_ key: Int32) -> String? {
        guard AXIsProcessTrusted() else {
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            return "Da permiso de Accesibilidad a VozKey para las teclas multimedia"
        }
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = Int((key << 16) | ((down ? 0xA : 0xB) << 8))
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0,
                               windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
        return nil
    }
}

/// The default output device, chosen by part of its name ("AirPods", "Altavoces").
enum AudioOutput {
    static func select(matching name: String) -> String? {
        guard let device = outputDevices().first(where: { $0.name.localizedCaseInsensitiveContains(name) }) else {
            return "No hay salida de audio «\(name)»"
        }
        var id = device.id
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                                UInt32(MemoryLayout<AudioDeviceID>.size), &id)
        return status == noErr ? nil : "No se pudo cambiar la salida (\(status))"
    }

    static func outputDevices() -> [(id: AudioDeviceID, name: String)] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                     mScope: kAudioDevicePropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return nil }
            var nameAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                         mScope: kAudioObjectPropertyScopeGlobal,
                                                         mElement: kAudioObjectPropertyElementMain)
            var name: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &nameSize, &name) == noErr,
                  let cf = name?.takeRetainedValue() else { return nil }
            return (id, cf as String)
        }
    }
}
