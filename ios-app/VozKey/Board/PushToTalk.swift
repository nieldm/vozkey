import Foundation
import Observation
import SwiftUI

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

    var enabled: Bool = UserDefaults.standard.object(forKey: "pttEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "pttEnabled") }
    }
    private var lastRaw: Data?

    /// Called for every `status` notification.
    func statusChanged(_ raw: Data) -> PTTTrigger.Action {
        defer { lastRaw = raw }
        return enabled ? PTTTrigger.action(old: lastRaw, new: raw) : .none
    }
}

struct PushToTalkView: View {
    @Bindable var ptt = PushToTalk.shared

    var body: some View {
        Form {
            Section {
                Toggle("Push to talk desde el Mac o la Deck", isOn: $ptt.enabled)
            } footer: {
                Text("Mantén R4 en la Deck, o el atajo de la app del Mac, y habla. Al soltar, VozKey envía el texto. La app tiene que estar abierta en el iPhone.")
            }
        }
        .navigationTitle("Push to talk")
    }
}
