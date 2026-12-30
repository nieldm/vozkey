import Foundation

/// Kitten TTS 2 Nano in Spanish, downloaded from Hugging Face at a fixed revision: the files the G2P and the
/// tests were checked against. One case, so it fits `ModelLibrary` like the speech models.
nonisolated enum KittenVoiceModel: String, DownloadableModel {
    case nano = "kitten-tts-2-nano-es"

    static let repo = "KittenML/kitten-tts-2-nano"
    static let revision = "0843ae614780b04e4260c91b601e374c4b81250d"

    var id: Self { self }
    var builtIn: Bool { false }
    var name: String { "Kitten TTS 2 Nano" }
    var detail: String { String(localized: "Unos 19,5 MB. Habla en español en el iPhone, sin conexión.") }

    static func download(_ model: Self, into base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let folder = base.appending(path: "files")
        try await HubFiles.download(repo: repo, revision: revision,
                                    only: [KittenSynthesizer.modelFile, KittenSynthesizer.voicesFile, KittenSynthesizer.vocabFile],
                                    into: folder, progress: progress)
        return folder
    }

    static func unload(_ model: Self) async { await KittenModels.shared.unload() }
}

/// Keeps Kitten loaded, so an answer starts at once. It loads when Kitten becomes the voice that would speak
/// (`preload`), or else with the first answer, and lets go when the model is deleted, when the voice goes back to the system's and on a memory warning; not in the
/// background, where the app may still speak. It synthesizes off the main thread, one piece at a time.
actor KittenModels {
    static let shared = KittenModels()
    private var loaded: (folder: URL, synthesizer: KittenSynthesizer)?

    /// `text` said by `voice` with the model in `folder`, loading it first if needed. See `KittenSynthesizer.audio`.
    func samples(of text: String, voice: KittenVoice, speed: Double, keepStart: Bool, folder: URL) throws -> [Float] {
        let synthesizer: KittenSynthesizer
        if let loaded, loaded.folder == folder {
            synthesizer = loaded.synthesizer
        } else {
            loaded = nil
            synthesizer = try KittenSynthesizer(folder: folder)
            loaded = (folder, synthesizer)
        }
        return try synthesizer.audio(of: text, voice: voice, speed: speed, keepStart: keepStart).samples
    }

    /// Loads the model in `folder` and says a word with it, so the first answer finds ONNX Runtime warm.
    func preload(folder: URL) {
        guard loaded?.folder != folder else { return }
        _ = try? samples(of: "Hola.", voice: .sofia, speed: 1, keepStart: true, folder: folder)
    }

    func unload() { loaded = nil }
}
