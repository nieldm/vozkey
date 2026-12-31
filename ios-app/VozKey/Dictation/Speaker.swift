import AVFoundation
import Observation

/// Says text aloud: a Plugin's answer, through `PluginContext.speak`, the Llamada's and the Ayudante's.
/// `voice` is whose words they are (an Agente's); nil, the voice of «Respuesta hablada».
protocol Speaker: AnyObject {
    /// Starts saying `text`, cutting off what it was saying, and returns without waiting for the end,
    /// so a long answer never counts against a plugin action's time. `rate` 1 is the normal pace.
    func speak(_ text: String, rate: Double, voice: PluginVoice?)
    /// Like `speak`, but returns once it is said or cut off.
    func speakToEnd(_ text: String, rate: Double, voice: PluginVoice?) async
    /// Cortar: stops what is being said; whoever waited for it goes on.
    func stop()
    /// What `voice` is called in the voice that would say it now.
    func name(of voice: PluginVoice) -> String
}

extension Speaker {
    func speakToEnd(_ text: String, rate: Double, voice: PluginVoice?) async { speak(text, rate: rate, voice: voice) }
    func stop() {}
    func name(of voice: PluginVoice) -> String { voice.name }
    /// In the voice of «Respuesta hablada»: what VozKey itself says.
    func speak(_ text: String, rate: Double) { speak(text, rate: rate, voice: nil) }
    func speakToEnd(_ text: String, rate: Double) async { await speakToEnd(text, rate: rate, voice: nil) }
}

/// The audio session while something is said. Each answer takes a turn; the session is set and let go on
/// `queue`, and only by the last turn that took it, so the end of one answer never cuts off the next.
nonisolated enum SpokenAudio {
    /// The session, the system voice and Kitten's audio engine are driven here, off the main thread:
    /// `AVSpeechSynthesisVoice(language:)` waits for it, so on it «Probar voz» froze the app (and Maestro with it).
    static let queue = DispatchQueue(label: "com.nieldm.vozkey.speaker")
    #if DEBUG
    /// Maestro launches with `-VozKeyMuted`: the voice plays at volume 0, so a flow keeps its timing
    /// but the simulator does not talk through the Mac's speakers.
    static let muted = ProcessInfo.processInfo.arguments.contains("-VozKeyMuted")
    #else
    static let muted = false
    #endif
    @MainActor private static var turns = 0
    /// Only read and written on `queue`.
    nonisolated(unsafe) private static var holder: Int?

    @MainActor static func newTurn() -> Int {
        turns += 1
        return turns
    }

    /// On `queue`: the session for speech, active.
    static func take(_ turn: Int) {
        dispatchPrecondition(condition: .onQueue(queue))
        holder = turn
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// On `queue`: lets the session go, unless another turn took it since.
    static func release(_ turn: Int) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard holder == turn else { return }
        holder = nil
        guard !CallKeepAlive.holdsSession else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// A system voice as `pick` sees it, so a test can give a device's list.
nonisolated struct SystemVoice: Equatable, Sendable {
    let identifier: String
    /// BCP 47: «es-ES».
    let language: String
    let gender: PluginVoice.Gender?
    /// `AVSpeechSynthesisVoiceQuality`: 1 compact, 2 enhanced, 3 premium.
    let quality: Int

    /// Nil for a voice no answer should get: a novelty or personal voice, or an Eloquence one («Grandpa», «Rocko»).
    init?(_ voice: AVSpeechSynthesisVoice) {
        guard voice.voiceTraits.isDisjoint(with: [.isNoveltyVoice, .isPersonalVoice]),
              !voice.identifier.hasPrefix("com.apple.eloquence") else { return nil }
        let gender: PluginVoice.Gender? = switch voice.gender {
        case .female: .female
        case .male: .male
        default: nil
        }
        self.init(identifier: voice.identifier, language: voice.language, gender: gender, quality: voice.quality.rawValue)
    }

    init(identifier: String, language: String, gender: PluginVoice.Gender?, quality: Int) {
        self.identifier = identifier
        self.language = language
        self.gender = gender
        self.quality = quality
    }

    /// The voice of `voice`'s gender in `language` (its region's first, else any of its language) that `variant`
    /// picks, the best quality first; nil when the device has none, and the default voice speaks.
    static func pick(_ voice: PluginVoice, language: String, among voices: [SystemVoice]) -> String? {
        let code = Locale.Language(identifier: language).languageCode
        let same = voices.filter { $0.gender == voice.gender && Locale.Language(identifier: $0.language).languageCode == code }
        let region = same.filter { $0.language.caseInsensitiveCompare(language) == .orderedSame }
        let pool = (region.isEmpty ? same : region).sorted { ($1.quality, $0.identifier) < ($0.quality, $1.identifier) }
        return pool.isEmpty ? nil : pool[voice.variant % pool.count].identifier
    }
}

/// The system voice, in the language of the dictation. It holds the audio session only while it speaks.
final class SystemSpeaker: NSObject, Speaker, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    /// The utterance being said; when it ends with no other after it, the session is let go.
    private var current: ObjectIdentifier?
    private var turn = 0
    /// Who waits for the current utterance to end (`speakToEnd`).
    private var waiting: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, rate: Double, voice: PluginVoice?) {
        let utterance = AVSpeechUtterance(string: text)
        let language = DictationSettings.shared.language.locale.identifier(.bcp47)
        utterance.rate = min(max(AVSpeechUtteranceDefaultSpeechRate * Float(rate), AVSpeechUtteranceMinimumSpeechRate),
                             AVSpeechUtteranceMaximumSpeechRate)
        if SpokenAudio.muted { utterance.volume = 0 }
        waiting?.resume()
        waiting = nil
        current = ObjectIdentifier(utterance)
        turn = SpokenAudio.newTurn()
        let turn = turn
        nonisolated(unsafe) let synthesizer = synthesizer
        nonisolated(unsafe) let said = utterance
        SpokenAudio.queue.async {
            // Looking up a voice waits on the main thread: called from it, it never returned.
            let installed = { AVSpeechSynthesisVoice.speechVoices().compactMap(SystemVoice.init) }
            said.voice = voice.flatMap { SystemVoice.pick($0, language: language, among: installed()) }
                .flatMap(AVSpeechSynthesisVoice.init(identifier:)) ?? AVSpeechSynthesisVoice(language: language)
            SpokenAudio.take(turn)
            synthesizer.stopSpeaking(at: .immediate)
            synthesizer.speak(said)
        }
    }

    func speakToEnd(_ text: String, rate: Double, voice: PluginVoice?) async {
        await withCheckedContinuation { continuation in
            speak(text, rate: rate, voice: voice)
            waiting = continuation
        }
    }

    func stop() {
        nonisolated(unsafe) let synthesizer = synthesizer
        SpokenAudio.queue.async { synthesizer.stopSpeaking(at: .immediate) }
    }

    #if DEBUG
    /// For `KittenBench`: the uptime (ns) each utterance started at, and the voice that says it.
    nonisolated(unsafe) static var onStart: (@Sendable (_ uptime: UInt64, _ voice: String?) -> Void)?

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Self.onStart?(DispatchTime.now().uptimeNanoseconds, utterance.voice?.identifier)
    }
    #endif

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finish(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finish(id) }
    }

    private func finish(_ id: ObjectIdentifier) {
        guard id == current else { return }
        current = nil
        waiting?.resume()
        waiting = nil
        let turn = turn
        SpokenAudio.queue.async { SpokenAudio.release(turn) }
    }
}
