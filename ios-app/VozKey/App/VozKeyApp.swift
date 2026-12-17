import AppIntents
import SwiftUI

@main
struct VozKeyApp: App {
    @State private var link = VozKeyLink()
    @State private var dictation = Dictation()

    var body: some Scene {
        WindowGroup {
            ContentView(link: link, dictation: dictation)
                .modifier(Themed())
        }
    }
}

/// Lets the Action button open VozKey already listening.
struct DictateIntent: AppIntent {
    static let title: LocalizedStringResource = "Dictar en VozKey"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        DictateRequest.pending = true
        NotificationCenter.default.post(name: DictateRequest.notification, object: nil)
        return .result()
    }
}

enum DictateRequest {
    static var pending = false
    static let notification = Notification.Name("VozKeyDictateRequest")
}

struct VozKeyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DictateIntent(), phrases: ["Dictar en \(.applicationName)"],
                    shortTitle: "Dictar", systemImageName: "mic.fill")
    }
}
