import AVFoundation
import FluidAudio
import Foundation
import Observation
import WhisperKit

/// Which on-device model turns speech into text. Raw values name the saved choice and the
/// download folder, so `parakeet` (v3) and `whisper` (large-v3 turbo) keep their first names.
nonisolated enum SpeechModel: String, DownloadableModel, Codable {
    case apple
    case parakeet, parakeetPhonon, parakeetRedux
    case whisperTiny, whisperBase, whisperSmall, whisper

    /// What runs it, and which weights.
    enum Engine {
        case apple
        case parakeet(AsrModelVersion)
        case whisper(variant: String)
    }

    enum Family: String, CaseIterable, Identifiable {
        case apple = "Apple", parakeet = "Parakeet (NVIDIA)", whisper = "Whisper (OpenAI)"
        var id: Self { self }
    }

    var id: Self { self }
    var builtIn: Bool { self == .apple }

    static func download(_ model: Self, into base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try await LocalModels.download(model, into: base, progress: progress)
    }

    static func unload(_ model: Self) async { await LocalModels.shared.unload(model) }

    var engine: Engine {
        switch self {
        case .apple: .apple
        case .parakeet: .parakeet(.v3)
        case .parakeetPhonon: .parakeet(.phonon25)
        case .parakeetRedux: .parakeet(.redux)
        case .whisperTiny: .whisper(variant: "openai_whisper-tiny")
        case .whisperBase: .whisper(variant: "openai_whisper-base")
        case .whisperSmall: .whisper(variant: "openai_whisper-small")
        case .whisper: .whisper(variant: "large-v3-v20240930_626MB")
        }
    }

    var family: Family {
        switch engine {
        case .apple: .apple
        case .parakeet: .parakeet
        case .whisper: .whisper
        }
    }

    var name: String {
        switch self {
        case .apple: "Apple"
        case .parakeet: "Parakeet v3"
        case .parakeetPhonon: "Parakeet Phonon-2.5"
        case .parakeetRedux: "Parakeet Redux"
        case .whisperTiny: "Whisper tiny"
        case .whisperBase: "Whisper base"
        case .whisperSmall: "Whisper small"
        case .whisper: "Whisper large-v3 turbo"
        }
    }

    /// Sizes and trade-offs as the libraries document them, not measured here.
    var detail: String {
        switch self {
        case .apple: String(localized: "Del sistema. Muestra el texto mientras hablas.")
        case .parakeet: String(localized: "Unos 460 MB. La referencia de Parakeet.")
        case .parakeetPhonon: String(localized: "Unos 360 MB. Precisión parecida a v3.")
        case .parakeetRedux: String(localized: "Unos 220 MB, el más pequeño. Más lento, y la primera carga tarda minutos.")
        case .whisperTiny: String(localized: "Unos 75 MB. El más rápido y el menos preciso.")
        case .whisperBase: String(localized: "Unos 145 MB. Rápido, precisión justa.")
        case .whisperSmall: String(localized: "Unos 480 MB. Equilibrado.")
        case .whisper: String(localized: "Unos 630 MB. El más preciso de Whisper.")
        }
    }
}

@Observable
final class DictationSettings {
    static let shared = DictationSettings()

    private static let modelKey = StorageKey("dictationSettings.model", default: SpeechModel.apple)
    private static let showLatencyKey = StorageKey("dictationSettings.showLatency", default: true)
    private static let sensitivityKey = StorageKey<Double>("dictationSettings.sensitivity", default: 0.5)
    private static let languageKey = StorageKey("dictationSettings.language", default: SpeechLanguage.spanish)
    private static let callPauseKey = StorageKey<Double>("dictationSettings.callPause", default: 0)

    var model: SpeechModel { didSet { storage[Self.modelKey] = model } }
    var showLatency: Bool { didSet { storage[Self.showLatencyKey] = showLatency } }
    /// How easily Parakeet and Whisper take sound as speech, 0 (only clear speech) to 1 (almost anything).
    var sensitivity: Double { didSet { storage[Self.sensitivityKey] = sensitivity } }
    /// The main language: speech models listen for it and the polish prompts name it.
    var language: SpeechLanguage { didSet { storage[Self.languageKey] = language } }
    /// Seconds of quiet that send what was said in a Llamada; 0 is Automático (`SendPause.length`).
    var callPause: Double { didSet { storage[Self.callPauseKey] = callPause } }

    /// How many times louder than the background noise speech must be: 6 at 0, 3 at 0.5, 1.5 at 1.
    var overNoise: Float { Float(6 * pow(0.25, sensitivity)) }

    private let storage: any SettingsStorage

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        model = storage[Self.modelKey]
        showLatency = storage[Self.showLatencyKey]
        sensitivity = storage[Self.sensitivityKey]
        language = storage[Self.languageKey]
        callPause = storage[Self.callPauseKey]
    }
}

/// A model that transcribes a whole recording at once: 16 kHz mono samples in, text out.
nonisolated protocol BatchTranscriber: Sendable {
    func transcribe(_ samples: [Float], language: String?, vocabulary: [String]) async throws -> String
}

/// Keeps one model loaded, since loading takes seconds. Only one: each holds hundreds of MB.
/// Callers asking for the model while it loads share that load instead of starting another.
actor LocalModels {
    static let shared = LocalModels()
    private var current: (model: SpeechModel, load: Task<any BatchTranscriber, Error>)?

    func transcriber(for model: SpeechModel, at folder: URL) async throws -> any BatchTranscriber {
        if let current, current.model == model { return try await current.load.value }
        let load = Task { () throws -> any BatchTranscriber in
            switch model.engine {
            case .parakeet(let version): try await ParakeetTranscriber.load(from: folder, version: version)
            case .whisper: try await WhisperTranscriber.load(from: folder)
            case .apple: preconditionFailure("Apple uses SpeechAnalyzer")
            }
        }
        current = (model, load)
        do {
            return try await load.value
        } catch {
            // A failed load is not kept, so the next dictation tries again.
            if current?.model == model { current = nil }
            throw error
        }
    }

    func unload(_ model: SpeechModel) {
        if current?.model == model { current = nil }
    }

    /// Lets go of the model; a dictation in progress keeps its own reference until it ends.
    func unloadAll() { current = nil }

    /// Downloads into `base` and returns the folder the model loads from.
    nonisolated static func download(_ model: SpeechModel, into base: URL,
                                     progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        switch model.engine {
        case .parakeet(let version):
            try await AsrModels.download(to: base.appending(path: "parakeet-v3"), version: version) { progress($0.fractionCompleted) }
        case .whisper(let variant):
            try await WhisperKit.download(variant: variant, downloadBase: base) { progress($0.fractionCompleted) }
        case .apple:
            preconditionFailure("Apple models come with the system")
        }
    }
}

nonisolated private struct ParakeetTranscriber: BatchTranscriber {
    let asr: AsrManager

    static func load(from folder: URL, version: AsrModelVersion) async throws -> Self {
        let models = try await AsrModels.load(from: folder, version: version)
        let asr = AsrManager(config: .default)
        try await asr.loadModels(models)
        return Self(asr: asr)
    }

    func transcribe(_ samples: [Float], language: String?, vocabulary: [String]) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        return try await asr.transcribe(samples, decoderState: &state, language: language.flatMap(Language.init)).text
    }
}

nonisolated private struct WhisperTranscriber: BatchTranscriber, @unchecked Sendable {
    let pipe: WhisperKit

    static func load(from folder: URL) async throws -> Self {
        Self(pipe: try await WhisperKit(WhisperKitConfig(modelFolder: folder.path(percentEncoded: false), download: false)))
    }

    func transcribe(_ samples: [Float], language: String?, vocabulary: [String]) async throws -> String {
        var options = DecodingOptions(task: .transcribe, language: language, detectLanguage: language == nil)
        if let prompt = VocabularyEcho.prompt(vocabulary), let tokenizer = pipe.tokenizer {
            // A leading space, as the words would follow earlier speech.
            options.promptTokens = tokenizer.encode(text: " " + prompt)
                .filter { $0 < tokenizer.specialTokens.specialTokenBegin }
        }
        let results = try await pipe.transcribe(audioArray: samples, decodeOptions: options)
        let text = results.map(\.text).joined(separator: " ")
        return VocabularyEcho.isEcho(text, vocabulary: vocabulary) ? "" : text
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
