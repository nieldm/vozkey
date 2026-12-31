import AppIntents
import SwiftUI

@main
struct VozKeyApp: App {
    @State private var link = VozKeyLink()
    @State private var dictation = Dictation()

    init() {
        StaleModelCache.clean()
        NoticePoster.shared.install()
        CallKeepAlive.shared.install()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(link: link, dictation: dictation)
                .modifier(Themed())
                .modifier(Splash())
                // One after the other: compiling Parakeet for the Neural Engine takes a lot of memory,
                // and with the polish model (or Kitten) loading beside it iOS ends the app.
                .task(id: "\(DictationSettings.shared.model)|\(PostProcessor.shared.model)|\(VoiceRouter.shared.kittenSpeaks)") {
                    #if DEBUG
                    // Measured alone: no other model loads beside it.
                    if KittenBench.requested { return await KittenBench.run() }
                    #endif
                    await dictation.preload()
                    await PostProcessor.shared.preload()
                    await VoiceRouter.shared.preloadKitten()
                }
                .onOpenURL { url in
                    guard let notice = Notice(url: url) else { return }
                    Task { await NoticePoster.shared.post(notice) }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    Task {
                        await LocalModels.shared.unloadAll()
                        await PolishModels.shared.unloadAll()
                        await KittenModels.shared.unload()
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
