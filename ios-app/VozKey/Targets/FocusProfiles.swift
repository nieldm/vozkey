import Foundation
import Observation

/// What the phone does depending on the app in focus on the active target, as its desktop
/// client (Mac app, Deck plugin) reports it: chat mode for some apps, app-only shortcuts.
@Observable
final class FocusProfiles {
    static let shared = FocusProfiles()

    /// App in focus on the active target, nil when its client reports nothing.
    var current: String?

    /// Chat mode follows the app in focus: on for these apps, off for the rest.
    var autoChat: Bool {
        didSet { storage[Self.autoChatKey] = autoChat }
    }
    var chatApps: [String] {
        didSet { storage[Self.chatAppsKey] = chatApps }
    }

    private static let autoChatKey = StorageKey("focusAutoChat", default: true)
    private static let chatAppsKey = StorageKey("focusChatApps", default: ["World of Warcraft"])
    private let storage: any SettingsStorage

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        autoChat = storage[Self.autoChatKey]
        chatApps = storage[Self.chatAppsKey]
    }

    /// Case- and accent-insensitive "contains", so "World of Warcraft" matches
    /// "World of Warcraft: Forever".
    static func matches(_ app: String?, _ pattern: String) -> Bool {
        let p = pattern.trimmingCharacters(in: .whitespaces)
        guard let app, !p.isEmpty else { return false }
        return app.range(of: p, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    func wantsChat(_ app: String) -> Bool {
        chatApps.contains { Self.matches(app, $0) }
    }
}
