#if DEBUG
import Foundation

/// What `KittenBench` measured, as `kitten-bench.json`. Times in ms, memory in MB (`phys_footprint`).
nonisolated struct KittenBenchReport: Codable, Sendable {
    struct Device: Codable, Sendable {
        let model: String
        let systemVersion: String
        let simulator: Bool
        let processorCount: Int
        let thermalStart: String
        let thermalEnd: String
        let lowPowerMode: Bool
        let build: String
        let ortIntraOpThreads: String
        /// Threads the process gained while `KittenSynthesizer(folder:)` loaded the model: ONNX Runtime's pool.
        let threadsAddedByLoad: Int
        let network: String
        /// What `AVAudioSession` adds after a buffer is on the player, before it is heard.
        let outputLatencyMs: Double
        let ioBufferMs: Double
        let muted: Bool
    }

    struct Model: Codable, Sendable {
        let name: String
        let revision: String
        let voice: String
        let downloadedThisRun: Bool
        let downloadSeconds: Double
    }

    /// From `KittenSpeaker.say` to the first buffer on the player; cold loads the model first.
    struct FirstAudio: Codable, Sendable {
        /// The first answer with no model loaded: one chosen Kitten and spoke before `preloadKitten` was done.
        let coldMs: Double
        /// The first answer after `KittenModels.preload`, as when the app opens with Kitten as the voice.
        let preloadedMs: Double
        /// `KittenSynthesizer(folder:)` alone, measured at the end, with the files in the page cache.
        let loadMs: Double
        let warm: KittenBenchStats
        let warmRuns: Int
        /// Synthesis of the same sentences (`rtf`): the rest of `warm` is the audio engine and the session.
        let synthesisOfSentences: KittenBenchStats
    }

    struct RTF: Codable, Sendable {
        struct Case: Codable, Sendable {
            let id: String
            let audioSeconds: Double
            /// Median of the rounds.
            let synthesisMs: Double
            let synthesisMsRange: [Double]
            /// Text to the model's ids (G2P and tokenizer), part of `synthesisMs`.
            let frontEndMs: Double
            let rtf: Double
            /// The highest footprint while it was synthesized.
            let peakMB: Double
        }

        let rounds: Int
        let cases: [Case]
        /// Over the cases' `rtf`.
        let stats: KittenBenchStats
    }

    struct Gaps: Codable, Sendable {
        struct Text: Codable, Sendable {
            let id: String
            let pieces: Int
            let expectedPieces: Int
            /// Pieces that were not ready when the audio before them ended.
            let count: Int
            let worstMs: Double
            /// The least time a piece was ready before the audio before it ended; negative is a gap.
            let minSlackMs: Double
        }

        let texts: [Text]
        let count: Int
        let worstMs: Double
    }

    struct Memory: Codable, Sendable {
        let beforeLoadMB: Double
        let afterLoadMB: Double
        /// While answers are said as the app says them, a sentence at a time: the first audios and `gaps`.
        let peakSpeakingMB: Double
        /// While `rtf` synthesizes whole texts (up to 350 phonemes at once), which the app never does.
        let peakDuringCorpusMB: Double
        let afterReleaseMB: Double
        let lifetimePeakMB: Double
        /// `peakSpeakingMB` minus before the load.
        let extraMB: Double
    }

    /// `SystemSpeaker`: from `speak` to `didStart`.
    struct SystemVoice: Codable, Sendable {
        let voice: String
        let coldMs: Double
        let warm: KittenBenchStats
        let warmRuns: Int
        /// The same sentences with 1.5 s between one's end and the next, as answers come in use.
        let spaced: KittenBenchStats
    }

    let runID: String
    let startedAt: Date
    let finishedAt: Date
    let device: Device
    let model: Model
    let firstAudio: FirstAudio
    let rtf: RTF
    let gaps: Gaps
    let memory: Memory
    let systemVoice: SystemVoice

    private static let ratio = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(3))

    var summary: String {
        let parts = [
            "Kitten bench \(device.model) iOS \(device.systemVersion)",
            "primer audio frío \(Int(firstAudio.coldMs)) ms, precargado \(Int(firstAudio.preloadedMs)) ms, tibio p50 \(Int(firstAudio.warm.median)) ms",
            "RTF p50 \(rtf.stats.median.formatted(Self.ratio)) máx \(rtf.stats.max.formatted(Self.ratio))",
            "huecos \(gaps.count) (peor \(Int(gaps.worstMs)) ms)",
            "memoria extra \(Int(memory.extraMB)) MB",
            "voz del sistema p50 \(Int(systemVoice.warm.median)) ms",
        ]
        return parts.joined(separator: ", ")
    }
}

/// Median, 90th percentile (nearest rank) and maximum.
nonisolated struct KittenBenchStats: Codable, Sendable {
    let median: Double
    let p90: Double
    let max: Double

    init(_ values: [Double]) {
        let sorted = values.sorted()
        func rank(_ fraction: Double) -> Double {
            sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int((fraction * Double(sorted.count)).rounded(.up)) - 1)]
        }
        median = sorted.isEmpty ? 0 : sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        p90 = rank(0.9)
        max = sorted.last ?? 0
    }
}
#endif
