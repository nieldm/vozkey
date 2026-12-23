import AVFoundation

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
final class SystemSpeaker: NSObject, Speaker, AVSpeechSynthesizerDelegate {
    static let shared = SystemSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    /// The utterance being said; when it ends with no other after it, the session is let go.
    private var current: ObjectIdentifier?
    /// Who waits for the current utterance to end (`speakToEnd`).
    private var waiting: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, rate: Double) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: DictationSettings.shared.language.locale.identifier(.bcp47))
        utterance.rate = min(max(AVSpeechUtteranceDefaultSpeechRate * Float(rate), AVSpeechUtteranceMinimumSpeechRate),
                             AVSpeechUtteranceMaximumSpeechRate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.stopSpeaking(at: .immediate)
        waiting?.resume()
        waiting = nil
        current = ObjectIdentifier(utterance)
        synthesizer.speak(utterance)
    }

    func speakToEnd(_ text: String, rate: Double) async {
        await withCheckedContinuation { continuation in
            speak(text, rate: rate)
            waiting = continuation
        }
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
        waiting?.resume()
        waiting = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
