import Foundation

/// In a Llamada, being quiet for a moment sends what was said, with no «publicar».
nonisolated struct SendPause {
    /// Quiet after the last word that sends. Parakeet and Whisper write a phrase only after a pause
    /// of their own (`PauseSegmenter.pause`), so they wait less here.
    /// `chosen`: the seconds set in Ajustes, 0 for Automático.
    static func length(for model: SpeechModel, chosen: Double = 0) -> Duration {
        guard chosen <= 0 else { return .milliseconds(Int(chosen * 1000)) }
        return model == .apple ? .seconds(2) : .milliseconds(1300)
    }

    /// What «Silencio para enviar» offers, in seconds; 0 is Automático.
    static let choices: [Double] = [0, 1, 1.5, 2, 2.5, 3, 4, 5]

    private(set) var lastHeard = ContinuousClock.now

    /// A word was written, or the user started or stopped talking.
    mutating func heard(at now: ContinuousClock.Instant = .now) { lastHeard = now }

    /// Whether `transcript` goes out now. `busy`: the user is talking, or a phrase is still being transcribed.
    func isOver(_ transcript: String, busy: Bool, length: Duration, now: ContinuousClock.Instant = .now) -> Bool {
        !busy && now - lastHeard >= length && !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
