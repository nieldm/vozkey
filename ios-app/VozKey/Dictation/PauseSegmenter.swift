import Foundation

/// Cuts 16 kHz mic audio into phrases at pauses, so a batch model can transcribe each phrase
/// while the user keeps talking, and spoken commands run at the end of a phrase as with Apple.
nonisolated struct PauseSegmenter {
    static let sampleRate = 16_000
    /// A chunk is speech when its RMS is this many times the background noise...
    var overNoise: Float = 3
    /// ...and at least this loud. The mic runs without gain, so speech can be quiet.
    var minLevel: Float = 0.002
    /// Silence after speech that ends a phrase.
    var pause = sampleRate * 7 / 10
    /// Speech shorter than this is a click or a breath, not a phrase.
    var minSpeech = sampleRate * 3 / 10
    /// A phrase this long is cut even without a pause.
    var maxPhrase = sampleRate * 25

    private var phrase: [Float] = []
    private var speech = 0
    private var silence = 0
    /// Background noise. Starts low, since the user may speak right away; drops to any quieter chunk,
    /// follows louder non-speech quickly and speech barely, so talking does not raise it.
    private var noise: Float = 0.002

    /// Speech has started and its phrase is not closed yet: the user is talking.
    var inSpeech: Bool { speech > 0 }

    /// Adds a chunk of audio and returns a phrase when this chunk completes one.
    mutating func append(_ chunk: [Float]) -> [Float]? {
        guard !chunk.isEmpty else { return nil }
        let rms = (chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)).squareRoot()
        let isSpeech = rms >= max(minLevel, noise * overNoise)
        noise = rms < noise ? rms : noise + (rms - noise) * (isSpeech ? 0.002 : 0.1)
        if isSpeech {
            speech += chunk.count
            silence = 0
        } else if speech > 0 {
            silence += chunk.count
        }
        // Keep only a little leading silence, so a phrase does not start with seconds of nothing.
        phrase += chunk
        if speech == 0, phrase.count > pause { phrase.removeFirst(phrase.count - pause) }

        let paused = speech > 0 && silence >= pause
        guard paused || phrase.count >= maxPhrase else { return nil }
        return take()
    }

    /// Returns what is left when the mic stops, or nil if it holds no speech.
    mutating func flush() -> [Float]? { take() }

    private mutating func take() -> [Float]? {
        defer { phrase = []; speech = 0; silence = 0 }
        return speech >= minSpeech ? phrase : nil
    }
}
