import AVFoundation
import FluidAudio
import Foundation
import Observation
import WhisperKit

/// Which on-device model turns speech into text.
nonisolated enum SpeechModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case apple, parakeet, whisper

    var id: Self { self }

    var name: String {
        switch self {
        case .apple: "Apple"
        case .parakeet: "Parakeet v3"
        case .whisper: "Whisper large-v3 turbo"
        }
    }

    var detail: String {
        switch self {
        case .apple: "Del sistema. Muestra el texto mientras hablas."
        case .parakeet: "NVIDIA, unos 600 MB."
        case .whisper: "OpenAI, unos 630 MB."
        }
    }
}

@Observable
final class DictationSettings {
    static let shared = DictationSettings()

    var model: SpeechModel { didSet { defaults.set(model.rawValue, forKey: key + ".model") } }
    var showLatency: Bool { didSet { defaults.set(showLatency, forKey: key + ".showLatency") } }
    /// How easily Parakeet and Whisper take sound as speech, 0 (only clear speech) to 1 (almost anything).
    var sensitivity: Double { didSet { defaults.set(sensitivity, forKey: key + ".sensitivity") } }

    /// How many times louder than the background noise speech must be: 6 at 0, 3 at 0.5, 1.5 at 1.
    var overNoise: Float { Float(6 * pow(0.25, sensitivity)) }

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "dictationSettings") {
        self.defaults = defaults
        self.key = key
        model = defaults.string(forKey: key + ".model").flatMap(SpeechModel.init) ?? .apple
        showLatency = defaults.object(forKey: key + ".showLatency") as? Bool ?? true
        sensitivity = defaults.object(forKey: key + ".sensitivity") as? Double ?? 0.5
    }
}

/// A model that transcribes a whole recording at once: 16 kHz mono samples in, text out.
nonisolated protocol BatchTranscriber: Sendable {
    func transcribe(_ samples: [Float]) async throws -> String
}

/// Loads each downloaded model once and keeps it, since loading takes seconds.
actor LocalModels {
    static let shared = LocalModels()
    private var loaded: [SpeechModel: any BatchTranscriber] = [:]

    func transcriber(for model: SpeechModel, at folder: URL) async throws -> any BatchTranscriber {
        if let t = loaded[model] { return t }
        let t: any BatchTranscriber = switch model {
        case .parakeet: try await ParakeetTranscriber.load(from: folder)
        case .whisper: try await WhisperTranscriber.load(from: folder)
        case .apple: preconditionFailure("Apple uses SpeechAnalyzer")
        }
        loaded[model] = t
        return t
    }

    func unload(_ model: SpeechModel) { loaded[model] = nil }

    /// Downloads into `base` and returns the folder the model loads from.
    nonisolated static func download(_ model: SpeechModel, into base: URL,
                                     progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        switch model {
        case .parakeet:
            try await AsrModels.download(to: base.appending(path: "parakeet-v3"), version: .v3) { progress($0.fractionCompleted) }
        case .whisper:
            try await WhisperKit.download(variant: WhisperTranscriber.variant, downloadBase: base) { progress($0.fractionCompleted) }
        case .apple:
            preconditionFailure("Apple models come with the system")
        }
    }
}

nonisolated private struct ParakeetTranscriber: BatchTranscriber {
    let asr: AsrManager

    static func load(from folder: URL) async throws -> Self {
        let models = try await AsrModels.load(from: folder, version: .v3)
        let asr = AsrManager(config: .default)
        try await asr.loadModels(models)
        return Self(asr: asr)
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        return try await asr.transcribe(samples, decoderState: &state, language: .spanish).text
    }
}

nonisolated private struct WhisperTranscriber: BatchTranscriber, @unchecked Sendable {
    static let variant = "large-v3-v20240930_626MB"
    let pipe: WhisperKit

    static func load(from folder: URL) async throws -> Self {
        Self(pipe: try await WhisperKit(WhisperKitConfig(modelFolder: folder.path(percentEncoded: false), download: false)))
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        let options = DecodingOptions(task: .transcribe, language: "es")
        let results = try await pipe.transcribe(audioArray: samples, decodeOptions: options)
        return results.map(\.text).joined(separator: " ")
    }
}

/// Converts mic buffers to the 16 kHz mono Float samples both local models take.
nonisolated final class SampleConverter: @unchecked Sendable {
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private let converter: AVAudioConverter

    init?(from input: AVAudioFormat) {
        guard let c = AVAudioConverter(from: input, to: Self.format) else { return nil }
        converter = c
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let ratio = Self.format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: capacity) else { return [] }
        var fed = false
        _ = converter.convert(to: out, error: nil) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard let data = out.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
    }
}
