import AppKit
import ApplicationServices

/// One app with a Dock icon and its window titles, as the phone's "Apps abiertas" page shows it.
struct OpenApp: Codable, Equatable {
    var id: String
    var name: String
    var active: Bool
    var windows: [String]
}

/// The message sent to the phone over the `host` DATA frame (docs/protocol.md).
struct ClientState: Codable, Equatable {
    var apps: [OpenApp]
}

enum OpenApps {
    static let maxWindows = 12
    static let maxTitle = 60

    static func snapshot() -> ClientState {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .map { app in
                OpenApp(id: app.bundleIdentifier!, name: app.localizedName ?? app.bundleIdentifier!,
                        active: app.isActive, windows: windowTitles(app.processIdentifier))
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return ClientState(apps: apps)
    }

    /// Titles need Accessibility permission; without it the list has apps only.
    private static func windowTitles(_ pid: pid_t) -> [String] {
        windows(pid).prefix(maxWindows).map { title(of: $0).map { String($0.prefix(maxTitle)) } ?? "" }
    }

    private static func windows(_ pid: pid_t) -> [AXUIElement] {
        guard AXIsProcessTrusted() else { return [] }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString,
                                            &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func title(of window: AXUIElement) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value)
        return value as? String
    }

    private static func app(_ id: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first
    }

    /// Brings the app forward, launching it if it is not running.
    static func activate(_ id: String) -> String? {
        if let app = app(id) {
            app.activate()
            return nil
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return "No encuentro la app \(id)"
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
        return nil
    }

    /// Argument "bundle id \t index \t title": the window with that title, else the one at
    /// that index (titles change, indexes shift; one of the two usually still holds).
    static func focusWindow(_ argument: String) -> String? {
        let parts = argument.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let index = Int(parts[1]), let app = app(parts[0]) else {
            return "Ventana no válida"
        }
        let all = windows(app.processIdentifier)
        guard let window = all.first(where: { title(of: $0) == parts[2] }) ?? (all.indices.contains(index) ? all[index] : nil) else {
            return "La ventana ya no existe"
        }
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        app.activate()
        return nil
    }
}

/// `host` DATA frames: [0x03, seq, payload]. `seq` bits 0-6 are the chunk index, bit 7 marks
/// the last chunk. The board relays each chunk to the phone as it comes.
enum DataFrames {
    static let chunkMax = 120
    static let maxChunks = 128

    static func frames(_ payload: Data) -> [Data] {
        let chunks = stride(from: 0, to: max(payload.count, 1), by: chunkMax).map {
            payload.subdata(in: $0..<min($0 + chunkMax, payload.count))
        }
        guard chunks.count <= maxChunks else { return [] }
        return chunks.enumerated().map { i, chunk in
            Data([0x03, UInt8(i) | (i == chunks.count - 1 ? 0x80 : 0)]) + chunk
        }
    }
}
