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
        didSet { UserDefaults.standard.set(autoChat, forKey: "focusAutoChat") }
    }
    var chatApps: [String] {
        didSet { UserDefaults.standard.set(chatApps, forKey: "focusChatApps") }
    }

    init() {
        autoChat = UserDefaults.standard.object(forKey: "focusAutoChat") as? Bool ?? true
        chatApps = UserDefaults.standard.stringArray(forKey: "focusChatApps") ?? ["World of Warcraft"]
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
