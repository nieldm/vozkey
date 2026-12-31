import UIKit
import UserNotifications

/// Posts notices to Notification Center and reports each outcome to `NoticeOutcome.file`.
/// It is the notification center's delegate, so a notice shows as a banner with the app open too.
final class NoticePoster: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticePoster()

    private let center = UNUserNotificationCenter.current()

    /// Call before the app finishes launching, so a tapped notice reaches the delegate.
    func install() { center.delegate = self }

    func post(_ notice: Notice) async {
        var outcome = NoticeOutcome(id: notice.id, status: .notDetermined, delivered: false)
        // The permission prompt only shows to an app on screen; in the background the notice waits for it.
        if await center.notificationSettings().authorizationStatus == .notDetermined,
           UIApplication.shared.applicationState != .background {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            outcome.status = .authorized
            do {
                try await center.add(UNNotificationRequest(identifier: notice.id, content: content(of: notice), trigger: nil))
                try? await Task.sleep(for: .seconds(1))
                outcome.delivered = await center.deliveredNotifications().contains { $0.request.identifier == notice.id }
            } catch {
                outcome.status = .failed
                outcome.error = error.localizedDescription
            }
        case .denied: outcome.status = .denied
        default: outcome.status = .notDetermined
        }
        if let file = NoticeOutcome.file, let data = try? JSONEncoder().encode(outcome) {
            try? data.write(to: file, options: .atomic)
        }
    }

    private func content(of notice: Notice) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        content.threadIdentifier = "vozkey-avisos"
        return content
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
