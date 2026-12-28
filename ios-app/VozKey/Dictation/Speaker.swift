import AVFoundation
import Observation

/// Says text aloud: a Plugin's answer, through `PluginContext.speak`.
protocol Speaker: AnyObject {
    /// Starts saying `text`, cutting off what it was saying, and returns without waiting for the end,
    /// so a long answer never counts against a plugin action's time. `rate` 1 is the system's normal pace.
    func speak(_ text: String, rate: Double)
    /// Like `speak`, but returns once it is said or cut off.
    func speakToEnd(_ text: String, rate: Double) async
}

extension Speaker {
    func speakToEnd(_ text: String, rate: Double) async { speak(text, rate: rate) }
}

/// The system voice, in the language of the dictation. It holds the audio session only while it speaks.
@Observable
final class SystemSpeaker: NSObject, Speaker, AVSpeechSynthesizerDelegate {
    static let shared = SystemSpeaker()
    /// Something is being said: a Llamada shows Cortar.
    private(set) var speaking = false
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    /// The utterance being said; when it ends with no other after it, the session is let go.
    @ObservationIgnored private var current: ObjectIdentifier?
    /// Who waits for the current utterance to end (`speakToEnd`).
    @ObservationIgnored private var waiting: CheckedContinuation<Void, Never>?
    /// The voice, the audio session and the synthesizer are driven here: `AVSpeechSynthesisVoice(language:)`
    /// waits for the main thread, so on it «Probar voz» froze the app for good (and Maestro with it).
    @ObservationIgnored private let audio = DispatchQueue(label: "com.nieldm.vozkey.speaker")
    #if DEBUG
    /// Maestro launches with `-VozKeyMuted`: the voice plays at volume 0, so a flow keeps its timing
    /// but the simulator does not talk through the Mac's speakers.
    private static let muted = ProcessInfo.processInfo.arguments.contains("-VozKeyMuted")
    #endif

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, rate: Double) {
        let utterance = AVSpeechUtterance(string: text)
        let language = DictationSettings.shared.language.locale.identifier(.bcp47)
        utterance.rate = min(max(AVSpeechUtteranceDefaultSpeechRate * Float(rate), AVSpeechUtteranceMinimumSpeechRate),
                             AVSpeechUtteranceMaximumSpeechRate)
        #if DEBUG
        if Self.muted { utterance.volume = 0 }
        #endif
        waiting?.resume()
        waiting = nil
        current = ObjectIdentifier(utterance)
        speaking = true
        nonisolated(unsafe) let synthesizer = synthesizer
        nonisolated(unsafe) let said = utterance
        audio.async {
            // Looking up a voice waits on the main thread: called from it, it never returned.
            said.voice = AVSpeechSynthesisVoice(language: language)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
            try? AVAudioSession.sharedInstance().setActive(true)
            synthesizer.stopSpeaking(at: .immediate)
            synthesizer.speak(said)
        }
    }

    func speakToEnd(_ text: String, rate: Double) async {
        await withCheckedContinuation { continuation in
            speak(text, rate: rate)
            waiting = continuation
        }
    }

    /// Cortar: stops what is being said; whoever waited for it goes on (a Llamada listens again).
    func stop() {
        nonisolated(unsafe) let synthesizer = synthesizer
        audio.async { synthesizer.stopSpeaking(at: .immediate) }
    }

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
        speaking = false
        waiting?.resume()
        waiting = nil
        audio.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}
