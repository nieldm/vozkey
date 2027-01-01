import Foundation
import FoundationModels
import MLX
import MLXFoundationModels
import MLXLLM
import MLXLMCommon
import Tokenizers

/// Which model polishes the dictated text. Apple's comes with the system; the others are
/// small open models, 4-bit MLX builds from Hugging Face, that run on the iPhone's GPU.
nonisolated enum PolishModel: String, DownloadableModel, Codable {
    case apple
    case qwen3Small = "qwen3-0.6b", gemma3 = "gemma3-1b", qwen3 = "qwen3-1.7b"
    /// `ExternalModel`: on a server, not on the phone.
    case external
    /// `CodexAccount`: the user's ChatGPT account, as Codex uses it.
    case codex

    var id: Self { self }
    /// Nothing to download.
    var builtIn: Bool { self == .apple || isRemote }
    /// Off the phone: the text leaves it.
    var isRemote: Bool { self == .external || self == .codex }
    /// Can run the Ayudante's Herramientas.
    var takesTools: Bool { self == .apple || self == .external }
    /// Runs on this app's GPU, which iOS takes away in the background.
    var needsGPU: Bool { !builtIn }

    /// The Hugging Face repository with its weights.
    var repo: String {
        switch self {
        case .apple, .external, .codex: ""
        case .qwen3Small: "mlx-community/Qwen3-0.6B-4bit"
        case .gemma3: "mlx-community/gemma-3-1b-it-qat-4bit"
        case .qwen3: "mlx-community/Qwen3-1.7B-4bit"
        }
    }

    var name: String {
        switch self {
        case .apple: "Apple"
        case .external: String(localized: "Modelo externo")
        case .codex: "Codex"
        case .qwen3Small: "Qwen3 0.6B"
        case .gemma3: "Gemma 3 1B"
        case .qwen3: "Qwen3 1.7B"
        }
    }

    /// Sizes as the repositories list them, not measured here.
    var detail: String {
        switch self {
        case .apple: String(localized: "Apple Intelligence, del sistema.")
        case .external: String(localized: "En un servidor compatible con la API de OpenAI. El texto sale del iPhone.")
        case .codex: String(localized: "Con tu cuenta de ChatGPT, sin clave de API. El texto sale del iPhone.")
        case .qwen3Small: String(localized: "Unos 350 MB. El más rápido.")
        case .gemma3: String(localized: "Unos 700 MB.")
        case .qwen3: String(localized: "Unos 1 GB. El mejor en español de los tres.")
        }
    }

    /// The local models get longer: a 1B model on the phone is slower than Apple's.
    var timeout: Duration { self == .apple ? .seconds(3) : .seconds(6) }

    /// Tokens that end a reply, so the model stops after the corrected text.
    var endTokens: Set<String> {
        switch self {
        case .gemma3: ["<end_of_turn>"]
        default: ["<|im_end|>"]
        }
    }

    /// Qwen3 thinks out loud by default; this switch in the instructions turns that off.
    var instructionSuffix: String { self == .qwen3Small || self == .qwen3 ? "\n/no_think" : "" }

    static func download(_ model: Self, into base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let folder = base.appending(path: "weights")
        try await HubFiles.download(repo: model.repo, into: folder, progress: progress)
        return folder
    }

    static func unload(_ model: Self) async { await PolishModels.shared.unload(model) }
}

/// Keeps one local language model, so it loads once and the first polish is quick.
final class PolishModels {
    static let shared = PolishModels()
    private var current: (model: PolishModel, language: MLXLanguageModel)?

    func language(for model: PolishModel, at folder: URL) -> MLXLanguageModel {
        if let current, current.model == model { return current.language }
        let configuration = ModelConfiguration(directory: folder, extraEOSTokens: model.endTokens)
        let load: MLXLanguageModel.ProgressContainerLoader = { _, progress in
            try await loadModelContainer(from: folder, using: TransformersTokenizerLoader(), progress: progress)
        }
        let language = MLXLanguageModel(configuration: configuration, capabilities: [],
                                        weightsLocation: { _ in folder }, load: load)
        current = (model, language)
        return language
    }

    func preload(_ model: PolishModel, at folder: URL) async {
        let language = language(for: model, at: folder)
        await Self.load(language)
    }

    /// An MLX error while loading is dropped here; outside `withError` it would end the app.
    nonisolated private static func load(_ language: MLXLanguageModel) async {
        try? await withError { try await language.preload() }
    }

    func unload(_ model: PolishModel) async {
        guard let current, current.model == model else { return }
        self.current = nil
        let language = current.language
        await language.evict()
    }

    func unloadAll() async {
        if let current { await unload(current.model) }
    }
}

/// Downloads every file of a Hugging Face model repository, reporting progress by bytes.
nonisolated enum HubFiles {
    private struct Entry: Decodable {
        let type: String
        let path: String
        let size: Int64?
    }

    /// The files of `repo` at `revision` (all but the hidden ones, or only those named in `only`) into `folder`.
    static func download(repo: String, revision: String = "main", only: Set<String>? = nil, into folder: URL,
                         progress: @escaping @Sendable (Double) -> Void) async throws {
        let list = URL(string: "https://huggingface.co/api/models/\(repo)/tree/\(revision)")!
        let (data, _) = try await URLSession.shared.data(from: list)
        let files = try JSONDecoder().decode([Entry].self, from: data)
            .filter { $0.type == "file" && !$0.path.hasPrefix(".") && only?.contains($0.path) != false }
        if let only, Set(files.map(\.path)) != only { throw URLError(.fileDoesNotExist) }
        let total = max(files.reduce(Int64(0)) { $0 + ($1.size ?? 0) }, 1)
        var done: Int64 = 0
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            try Task.checkCancellation()
            let remote = URL(string: "https://huggingface.co/\(repo)/resolve/\(revision)/\(file.path)")!
            let before = done
            let watcher = ByteProgress { written in progress(Double(before + written) / Double(total)) }
            let (temporary, response) = try await URLSession.shared.download(from: remote, delegate: watcher)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let target = folder.appending(path: file.path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: temporary, to: target)
            done += file.size ?? 0
            progress(Double(done) / Double(total))
        }
    }
}

nonisolated private final class ByteProgress: NSObject, URLSessionDownloadDelegate, Sendable {
    let report: @Sendable (Int64) -> Void
    init(report: @escaping @Sendable (Int64) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        report(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}

/// Loads the tokenizer with swift-transformers and adapts it to MLX's protocol.
nonisolated private struct TransformersTokenizerLoader: MLXLMCommon.TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        TokenizerBridge(upstream: try await AutoTokenizer.from(modelFolder: directory))
    }
}

nonisolated private struct TokenizerBridge: MLXLMCommon.Tokenizer {
    let upstream: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? { upstream.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { upstream.convertIdToToken(id) }
    var bosToken: String? { upstream.bosToken }
    var eosToken: String? { upstream.eosToken }
    var unknownToken: String? { upstream.unknownToken }

    func applyChatTemplate(messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
                           additionalContext: [String: any Sendable]?) throws -> [Int] {
        do {
            return try upstream.applyChatTemplate(messages: messages, tools: tools, additionalContext: additionalContext)
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}
