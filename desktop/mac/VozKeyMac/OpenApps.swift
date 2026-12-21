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
                        active: app.isActive, windows: windows(app.processIdentifier).map(\.title))
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return ClientState(apps: apps)
    }

    /// A window as the phone sees it: its title cut to `maxTitle`, and what brings it forward.
    private struct Window {
        var title: String
        var element: AXUIElement
        /// A Window menu item (pressing it switches Space), not the window itself.
        var inMenu: Bool
    }

    /// The app's windows in the order of its Window menu, which lists them on every Space,
    /// full screen and minimized. `kAXWindows` sees the current Space only, so it is the
    /// fallback for apps whose Window menu lists no windows. Needs Accessibility permission;
    /// without it the list has apps only.
    private static func windows(_ pid: pid_t) -> [Window] {
        guard AXIsProcessTrusted() else { return [] }
        let app = AXUIElementCreateApplication(pid)
        let menuItems = windowMenuItems(app)
        let inMenu = !menuItems.isEmpty
        let found = inMenu ? menuItems : elements(app, kAXWindowsAttribute)
        return found.prefix(maxWindows).map {
            Window(title: String(title(of: $0).prefix(maxTitle)), element: $0, inMenu: inMenu)
        }
    }

    /// AppKit adds items with these AX identifiers only to the Window menu, whatever its
    /// localized title ("Window", "Ventana").
    private static let windowMenuMarkers: Set<String> = ["_zoomFill:", "_removeWindowFromStageManagerSet:", "miniaturizeAll:"]
    /// The identifier AppKit gives the Window menu's item for each window (its action).
    private static let windowItemID = "makeKeyAndOrderFront:"

    private static func windowMenuItems(_ app: AXUIElement) -> [AXUIElement] {
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &bar) == .success,
              let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        for barItem in elements(bar as! AXUIElement, kAXChildrenAttribute).reversed() {
            guard let menu = elements(barItem, kAXChildrenAttribute).first else { continue }
            let items = elements(menu, kAXChildrenAttribute)
            let ids = items.map { identifier(of: $0) }
            if ids.contains(where: windowMenuMarkers.contains) {
                return zip(items, ids).filter { $0.1 == windowItemID }.map(\.0)
            }
        }
        return []
    }

    private static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value as? [AXUIElement] ?? []
    }

    private static func title(of element: AXUIElement) -> String {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &value)
        return value as? String ?? ""
    }

    private static func identifier(of element: AXUIElement) -> String {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXIdentifierAttribute as CFString, &value)
        return value as? String ?? ""
    }

    /// An open app whose name contains `name`, as the phone's app buttons name it; never launches one.
    private static func openApp(named name: String) -> NSRunningApplication? {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        return matchIndex(name, in: apps.map { $0.localizedName ?? "" }).map { apps[$0] }
    }

    /// The exact name first, then the first that contains it, ignoring case and accents.
    static func matchIndex(_ name: String, in names: [String]) -> Int? {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return nil }
        return names.firstIndex { $0.compare(n, options: options) == .orderedSame }
            ?? names.firstIndex { $0.range(of: n, options: options) != nil }
    }

    private static func app(_ id: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first
    }

    /// Brings the app forward, launching it if it is not running.
    static func activate(_ id: String) -> String? {
        if let app = app(id) ?? openApp(named: id) {
            app.activate()
            return nil
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return "No encuentro la app \(id)"
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
        return nil
    }

    /// HOST_ACTION arguments are at most this many bytes (docs/protocol.md); the phone cuts longer ones.
    static let argumentMax = 64

    /// Argument "bundle id \t index \t title", where index is -1 for a saved window button.
    /// When the window is gone, brings the app forward (opening it) and says so.
    static func focusWindow(_ argument: String) -> String? {
        let parts = argument.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let index = Int(parts[1]) else { return "Ventana no válida" }
        let running = app(parts[0])
        let all = running.map { windows($0.processIdentifier) } ?? []
        let cut = argument.utf8.count > argumentMax - 4 // the phone may have cut the title
        guard let running, let found = pick(all.map(\.title), index: index, title: parts[2], cut: cut) else {
            return activate(parts[0]) ?? "La ventana ya no existe"
        }
        let window = all[found]
        AXUIElementPerformAction(window.element, (window.inMenu ? kAXPressAction : kAXRaiseAction) as CFString)
        running.activate()
        return nil
    }

    /// Which of `titles` the phone means: the one at `index` if its title still matches (titles
    /// can repeat), else the first with that title, else the one at `index`. A `cut` title
    /// matches the start of a longer one.
    static func pick(_ titles: [String], index: Int, title: String, cut: Bool) -> Int? {
        let matches = { (t: String) in t == title || (cut && !title.isEmpty && t.hasPrefix(title)) }
        if titles.indices.contains(index), matches(titles[index]) { return index }
        return titles.firstIndex(where: matches) ?? (titles.indices.contains(index) ? index : nil)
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
