import UIKit
import UserNotifications

/// Posts notices to Notification Center and reports each outcome to `NoticeOutcome.file`.
/// It is the notification center's delegate, so a notice shows as a banner with the app open too,
/// and a tapped notice from an Agente sets `tappedAgent` for the main screen to open its chat.
@Observable
final class NoticePoster: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticePoster()
    nonisolated static let agentKey = "agente"

    /// The terminal address of the Agente whose notice was tapped, until the main screen opens its chat.
    var tappedAgent: String?

    @ObservationIgnored private let center = UNUserNotificationCenter.current()

    /// Call before the app finishes launching, so a tapped notice reaches the delegate.
    func install() { center.delegate = self }

    /// Posts `notice` while the app is in the background or the phone locked; on screen it says the same itself.
    func postUnlessOnScreen(_ notice: Notice) {
        guard UIApplication.shared.applicationState != .active else { return }
        Task { await post(notice) }
    }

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
        content.threadIdentifier = notice.agent.map { "vozkey-avisos-\($0)" } ?? "vozkey-avisos"
        if let agent = notice.agent { content.userInfo = [Self.agentKey: agent] }
        return content
    }

    // The completion-handler forms, answered on the main thread: UIKit asserts there once the user
    // taps a notice (the async form answered off it, and the app aborted).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let tapped = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let agent = tapped ? response.notification.request.content.userInfo[Self.agentKey] as? String : nil
        nonisolated(unsafe) let done = completionHandler
        DispatchQueue.main.async {
            MainActor.assumeIsolated { if let agent { self.tappedAgent = agent } }
            done()
        }
    }
}
