import Foundation
import Observation

/// The app's one `Speaker`: it picks the voice of each answer. Kitten says it when it is the chosen voice, the
/// dictation is in Spanish (or in Automático with the iPhone in Spanish) and its model is on the phone; otherwise,
/// and for whatever Kitten could not say, the system voice. An answer in an Agente's voice (`PluginVoice`) gets that
/// engine's voice of its gender. A new answer cuts off the one before.
@Observable
final class VoiceRouter: Speaker {
    static let shared = VoiceRouter()
    /// Something is being said: a Llamada shows Cortar.
    private(set) var speaking = false
    /// Why Kitten could not speak the last time, until it speaks again.
    private(set) var kittenFailure: String?

    @ObservationIgnored private let system: any Speaker
    @ObservationIgnored private let kitten: any KittenSpeaking
    @ObservationIgnored private let settings: VoiceSettings
    @ObservationIgnored private let locale: () -> Locale
    @ObservationIgnored private let kittenReady: () -> Bool
    @ObservationIgnored private var current: Task<Void, Never>?
    @ObservationIgnored private var turn = 0

    init(system: any Speaker = SystemSpeaker(), kitten: any KittenSpeaking = KittenSpeaker(), settings: VoiceSettings = .shared,
         locale: @escaping () -> Locale = { DictationSettings.shared.language.locale },
         kittenReady: @escaping () -> Bool = { Libraries.kitten.state(of: .nano) == .ready }) {
        self.system = system
        self.kitten = kitten
        self.settings = settings
        self.locale = locale
        self.kittenReady = kittenReady
    }

    /// The Kitten voice that says the next answer in `voice` (nil: the one chosen in «Respuesta hablada»),
    /// or nil for the system voice.
    func kittenVoice(for voice: PluginVoice?) -> KittenVoice? {
        guard settings.engine == .kitten, locale().language.languageCode == .spanish, kittenReady() else { return nil }
        return voice.map(KittenVoice.init) ?? settings.kittenVoice
    }

    /// Kitten would say the next answer: the app keeps its model loaded (`preloadKitten`).
    var kittenSpeaks: Bool { kittenVoice(for: nil) != nil }

    /// Loads Kitten when it would say the next answer, so the first one does not wait for the model.
    func preloadKitten() async {
        guard kittenSpeaks, let folder = Libraries.kitten.folder(for: .nano) else { return }
        await KittenModels.shared.preload(folder: folder)
    }

    /// Kitten's name for `voice` when Kitten would say it, else the system's «Femenina 1».
    func name(of voice: PluginVoice) -> String { kittenVoice(for: voice)?.name ?? voice.name }

    func speak(_ text: String, rate: Double, voice: PluginVoice?) { start(text, rate: rate, voice: voice) }

    func speakToEnd(_ text: String, rate: Double, voice: PluginVoice?) async { await start(text, rate: rate, voice: voice).value }

    func stop() {
        current?.cancel()
        current = nil
        speaking = false
        system.stop()
        kitten.stop()
    }

    @discardableResult private func start(_ text: String, rate: Double, voice: PluginVoice?) -> Task<Void, Never> {
        stop()
        turn += 1
        let mine = turn
        speaking = true
        let task = Task {
            await say(text, rate: rate, voice: voice)
            if turn == mine {
                speaking = false
                current = nil
            }
        }
        current = task
        return task
    }

    /// `rate` is Kitten's `speed`: both take 1 as the normal pace.
    private func say(_ text: String, rate: Double, voice: PluginVoice?) async {
        guard let kittenVoice = kittenVoice(for: voice) else { return await system.speakToEnd(text, rate: rate, voice: voice) }
        do throws(KittenFailure) {
            try await kitten.say(text, voice: kittenVoice, speed: rate)
            kittenFailure = nil
        } catch {
            kittenFailure = error.reason
            guard !Task.isCancelled, !error.unsaid.isEmpty else { return }
            await system.speakToEnd(error.unsaid, rate: rate, voice: voice)
        }
    }
}
