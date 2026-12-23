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
                .task(id: DictationSettings.shared.model) { dictation.preload() }
                .task(id: PostProcessor.shared.model) { PostProcessor.shared.preload() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    Task {
                        await LocalModels.shared.unloadAll()
                        await PolishModels.shared.unloadAll()
                    }
                }
        }
    }
}

struct VozKeyShortcuts: AppShortcutsProvider {
    /// Cada frase lleva el nombre de la app. «Abre VozKey y graba» por si Siri toma «Llama a» por una llamada.
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DictateIntent(), phrases: [
            "Dictar en \(.applicationName)",
            "Dicta con \(.applicationName)",
            "Escribe con \(.applicationName)",
            "Graba con \(.applicationName)",
            "Llama a \(.applicationName)",
            "Abre \(.applicationName) y graba",
            "Dicta en \(\.$target) con \(.applicationName)",
            "Escribe en \(\.$target) con \(.applicationName)",
        ], shortTitle: "Dictar", systemImageName: "mic.fill")
    }
}
