import OSLog
import SwiftUI
import UserNotifications

/// Posts the notice given in the launch arguments (`-body`, `-title`, `-subtitle`, `-id`) and
/// writes the outcome to `Documents/ultimo-aviso.json`, which scripts/notify.sh copies back.
@main
struct AvisosApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 12) {
                Image(systemName: "bell.badge")
                    .font(.largeTitle)
                Text("Avisos de VozKey")
                    .font(.headline)
                Text("El Mac envía los avisos con scripts/notify.sh.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
            // iOS shows the permission prompt only to an app on screen: scripts/notify.sh --setup opens it.
            .task {
                let center = UNUserNotificationCenter.current()
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        let arguments = UserDefaults.standard
        guard let body = arguments.string(forKey: "body") else {
            log.notice("Sin -body: no hay aviso que enviar")
            return true
        }
        let notice = Notice(
            id: arguments.string(forKey: "id") ?? UUID().uuidString,
            title: arguments.string(forKey: "title") ?? "VozKey",
            subtitle: arguments.string(forKey: "subtitle"),
            body: body
        )
        // Launched in the background by the script: keep running until the notice is posted.
        let task = application.beginBackgroundTask(withName: "aviso")
        Task {
            await Self.post(notice)
            application.endBackgroundTask(task)
        }
        return true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    private static func post(_ notice: Notice) async {
        let center = UNUserNotificationCenter.current()
        var outcome = Outcome(id: notice.id, status: "unknown", delivered: false, error: nil)
        log.notice("Enviando aviso \(notice.id, privacy: .public)")
        do {
            let status = await center.notificationSettings().authorizationStatus
            outcome.status = Self.describe(status)
            if status == .authorized || status == .provisional || status == .ephemeral {
                let content = UNMutableNotificationContent()
                content.title = notice.title
                if let subtitle = notice.subtitle { content.subtitle = subtitle }
                content.body = notice.body
                content.sound = .default
                content.threadIdentifier = "vozkey-avisos"
                let request = UNNotificationRequest(identifier: notice.id, content: content, trigger: nil)
                try await center.add(request)
                try? await Task.sleep(for: .seconds(1))
                let delivered = await center.deliveredNotifications()
                outcome.delivered = delivered.contains { $0.request.identifier == notice.id }
            }
        } catch {
            outcome.error = error.localizedDescription
        }
        log.notice("Aviso \(outcome.id, privacy: .public): \(outcome.status, privacy: .public), \(outcome.delivered)")
        Self.write(outcome)
    }

    private static func describe(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized: "authorized"
        case .denied: "denied"
        case .notDetermined: "notDetermined"
        case .provisional: "provisional"
        case .ephemeral: "ephemeral"
        @unknown default: "unknown"
        }
    }

    private static func write(_ outcome: Outcome) {
        guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let data = try? JSONEncoder().encode(outcome) else { return }
        try? data.write(to: folder.appending(path: "ultimo-aviso.json"), options: .atomic)
    }
}

private let log = Logger(subsystem: "com.nieldm.vozkey.avisos", category: "aviso")

private struct Notice {
    let id: String
    let title: String
    let subtitle: String?
    let body: String
}

private struct Outcome: Encodable {
    let id: String
    var status: String
    var delivered: Bool
    var error: String?
}
