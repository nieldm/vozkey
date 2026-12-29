import Foundation

/// What Kitten said for one text: 24 kHz mono samples, and the frames each token of each chunk lasted.
nonisolated struct KittenAudio: Equatable, Sendable {
    var samples: [Float]
    var durations: [[Int64]]
}

/// Kitten TTS 2 Nano loaded from its folder: the ONNX model, its vocab and the Spanish voice pack.
/// Text in, samples out, as kittenml's `generate`: the start pause of the first chunk is kept, the end token's
/// frames are cut, 5 ms fades, 0.15 s of silence between chunks.
nonisolated final class KittenSynthesizer {
    static let modelFile = "kitten_tts_2_nano_es.onnx"
    static let voicesFile = "voices_es.npz"
    static let vocabFile = "vocab.json"
    static let sampleRate = 24_000
    /// Silence between chunks: 0.15 s.
    static let gap = sampleRate * 15 / 100

    private let session: ONNXSession
    private let tokenizer: KittenTokenizer
    private let voices: KittenVoicePack

    init(folder: URL) throws {
        session = try ONNXSession(model: folder.appending(path: Self.modelFile))
        tokenizer = try KittenTokenizer(vocabURL: folder.appending(path: Self.vocabFile))
        voices = try KittenVoicePack(contentsOf: folder.appending(path: Self.voicesFile))
    }

    /// `text` said by `voice`; `speed` above 1 speaks faster. Without `keepStart`, the pause before the first
    /// sound is cut too, for text that follows other audio.
    func audio(of text: String, voice: KittenVoice, speed: Double, keepStart: Bool = true) throws -> KittenAudio {
        var audio = KittenAudio(samples: [], durations: [])
        for (index, chunk) in tokenizer.chunks(text).enumerated() {
            let (samples, durations) = try run(chunk, voice: voice, speed: speed, keepStart: keepStart && index == 0)
            if index > 0 { audio.samples += repeatElement(0, count: Self.gap) }
            audio.samples += samples
            audio.durations.append(durations)
        }
        return audio
    }

    /// kittenml's `_chunk`.
    private func run(_ chunk: KittenChunk, voice: KittenVoice, speed: Double, keepStart: Bool) throws -> ([Float], [Int64]) {
        let out = try session.run([
            "input_ids": .int64(shape: [1, chunk.inputIDs.count], values: chunk.inputIDs),
            "style": .float(shape: [1, KittenVoicePack.width], values: try voices.style(voice, row: chunk.styleRow)),
            "speed": .float(shape: [1], values: [Float(speed)]),
        ], outputs: ["waveform", "durations"])
        guard case let .float(_, waveform) = out["waveform"], case let .int64(_, durations) = out["durations"],
              let first = durations.first, let last = durations.last else {
            throw KittenError(message: "Kitten devolvió algo que no es audio")
        }
        var samples = waveform.map { min(max($0, -1), 1) }
        let total = durations.reduce(0, +)
        // Python's round: halves go to the even neighbour.
        let perFrame = max(1, Int((Double(samples.count) / Double(max(total, 1))).rounded(.toNearestOrEven)))
        let lead = keepStart ? 0 : max(0, Int(first) - 1) * perFrame
        let trail = max(0, Int(last) - 1) * perFrame
        if lead + trail + perFrame < samples.count { samples = Array(samples[lead..<samples.count - trail]) }
        Self.fade(&samples)
        return (samples, durations)
    }

    /// ~5 ms in and out (120 samples, or an eighth of a short chunk), as numpy's `linspace`.
    private static func fade(_ samples: inout [Float]) {
        let count = min(120, samples.count / 8)
        guard count > 0 else { return }
        for index in 0..<count {
            let step = count == 1 ? 0 : Float(Double(index) / Double(count - 1))
            samples[index] *= step
            samples[samples.count - count + index] *= count == 1 ? 1 : 1 - step
        }
    }
}
