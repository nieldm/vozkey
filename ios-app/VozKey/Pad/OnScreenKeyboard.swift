import Foundation
import GameController
import UIKit

/// The iPhone's on-screen keyboard while the board is its USB keyboard. iOS hides it then, and Expulsar
/// shows or hides it. iOS does not say which one is next, so this keeps count.
final class OnScreenKeyboard {
    static let shared = OnScreenKeyboard()

    private(set) var shown = false
    /// This iPhone has a hardware keyboard.
    private let plugged: () -> Bool
    private var observers: [any NSObjectProtocol] = []

    init(plugged: @escaping () -> Bool = { GCKeyboard.coalesced != nil }, center: NotificationCenter = .default) {
        self.plugged = plugged
        observers = [
            // Unplugged: the next time it is connected, iOS starts by hiding the keyboard.
            center.addObserver(forName: .GCKeyboardDidDisconnect, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.shown = false }
            },
            // In this app the keyboard can be seen, which corrects the count.
            center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { [weak self] note in
                let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
                MainActor.assumeIsolated { self?.appeared(frame) }
            },
        ]
    }

    /// With a hardware keyboard iOS may show only a low bar, which is not the keyboard.
    func appeared(_ frame: CGRect) {
        if frame.height > 200 { shown = true }
    }

    /// An Expulsar went out to `target`.
    func ejected(target: UInt8?) {
        if isHere(target) { shown.toggle() }
    }

    /// The dictation ended: shows the keyboard, unless it is already up or the board types somewhere else.
    func show(target: UInt8?, link: any BoardSender) async {
        guard isHere(target), !shown else { return }
        do {
            try await link.send(command: VozKeyProtocol.media(target: VozKeyProtocol.usbTarget, .eject))
            shown = true
        } catch {
            // Not sent: the next dictation tries again.
        }
    }

    private func isHere(_ target: UInt8?) -> Bool { target == VozKeyProtocol.usbTarget && plugged() }
}
