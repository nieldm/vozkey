import Foundation
import Observation

/// Push to talk from a desktop client: the board sets `status` byte 4 bit 4 while the
/// button (R4 on the Deck, a shortcut on the Mac) is held. Works with VozKey in foreground.
enum PTTTrigger {
    enum Action: Equatable { case none, start, stop }

    static let pttFlag: UInt8 = 0x10

    /// `old` and `new` are raw 8-byte `status` values; `old` is nil on the first read.
    static func action(old: Data?, new: Data) -> Action {
        guard let old, old.count == 8, new.count == 8 else { return .none }
        let was = old[4] & pttFlag != 0, now = new[4] & pttFlag != 0
        if !was && now { return .start }
        if was && !now { return .stop }
        return .none
    }
}

@Observable
final class PushToTalk {
    static let shared = PushToTalk()

    private static let enabledKey = StorageKey("pttEnabled", default: true)
    private let storage: any SettingsStorage

    var enabled: Bool {
        didSet { storage[Self.enabledKey] = enabled }
    }
    private var lastRaw: Data?

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        enabled = storage[Self.enabledKey]
    }

    /// Called for every `status` notification.
    func statusChanged(_ raw: Data) -> PTTTrigger.Action {
        defer { lastRaw = raw }
        return enabled ? PTTTrigger.action(old: lastRaw, new: raw) : .none
    }
}
