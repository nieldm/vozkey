import AVFoundation

/// Says text aloud: a Plugin's answer, through `PluginContext.speak`.
protocol Speaker: AnyObject {
    /// Returns once the text has been said, or cut off by the next one.
    func speak(_ text: String) async
}

/// The system voice, in the language of the dictation.
final class SystemSpeaker: NSObject, Speaker, AVSpeechSynthesizerDelegate {
    static let shared = SystemSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private var waiting: [ObjectIdentifier: CheckedContinuation<Void, Never>] = [:]

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) async {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: DictationSettings.shared.language.locale.identifier(.bcp47))
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.stopSpeaking(at: .immediate)
        await withCheckedContinuation { continuation in
            waiting[ObjectIdentifier(utterance)] = continuation
            synthesizer.speak(utterance)
        }
        if waiting.isEmpty { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finish(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finish(id) }
    }

    private func finish(_ id: ObjectIdentifier) { waiting.removeValue(forKey: id)?.resume() }
}
