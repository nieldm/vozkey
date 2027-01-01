import Foundation
import Observation

/// A model on a server that speaks OpenAI's chat API («/chat/completions»): OpenAI, OpenRouter, Groq, or
/// Ollama and LM Studio on a computer. The text leaves the iPhone, so it is used only when chosen in Pulir.
@Observable
final class ExternalModel {
    static let shared = ExternalModel()
    private static let addressKey = StorageKey("VozKeyExternalModel.address", default: "")
    private static let nameKey = StorageKey("VozKeyExternalModel.name", default: "")

    /// As written: «https://api.openai.com/v1», «mac.local:11434».
    var address: String { didSet { storage[Self.addressKey] = address } }
    /// The model's name on that server.
    var name: String { didSet { storage[Self.nameKey] = name } }

    @ObservationIgnored private let storage: any SettingsStorage
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let send: (URLRequest) async throws -> (Data, URLResponse)

    init(storage: any SettingsStorage = UserDefaultsStorage.app,
         secrets: any SecretStore = KeychainSecretStore(namespace: "externalModel"),
         send: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }) {
        self.storage = storage
        self.secrets = secrets
        self.send = send
        address = storage[Self.addressKey]
        name = storage[Self.nameKey]
    }

    var isConfigured: Bool { endpoint != nil && !trimmedName.isEmpty }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var endpoint: URL? { Self.endpoint(address) }

    /// Where the chat requests go. Without a scheme it is https, or http for a local name or address;
    /// without a path it is «/v1», which all of these servers use.
    static func endpoint(_ address: String) -> URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            text = (isLocal(String(text.prefix { $0 != "/" && $0 != ":" })) ? "http://" : "https://") + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false else { return nil }
        if url.path().hasSuffix("/chat/completions") { return url }
        return url.appending(path: url.path().isEmpty ? "v1/chat/completions" : "chat/completions")
    }

    /// A name or address of the local network or the tailnet: Ollama, LM Studio or llama.cpp on a computer.
    static func isLocal(_ host: String) -> Bool {
        host.hasSuffix(".local") || !host.contains(".") || host.allSatisfy { $0.isNumber || $0 == "." }
    }

    /// On a computer, not a cloud service.
    var isLocal: Bool { endpoint?.host().map(Self.isLocal) ?? false }

    // MARK: Key

    /// The key belongs to one server: with another address (typed, or from a backup) it is not sent there.
    private var keyName: String? {
        endpoint.map { "\($0.scheme ?? "")://\($0.host() ?? ""):\($0.port ?? 0)".lowercased() }
    }

    var key: String {
        guard let keyName, let data = try? secrets.read(keyName) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    func saveKey(_ key: String) throws {
        guard let keyName else { return }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty { try secrets.delete(keyName) } else { try secrets.write(Data(key.utf8), for: keyName) }
    }

    // MARK: Chat

    enum Failure: LocalizedError, Equatable {
        case notConfigured
        case server(Int, String)
        case unreadable

        var errorDescription: String? {
            switch self {
            case .notConfigured: String(localized: "Falta la dirección o el nombre del modelo")
            case .server(let code, let message): message.isEmpty ? String(localized: "El servidor respondió \(code)") : "\(code): \(message)"
            case .unreadable: String(localized: "El servidor no respondió como la API de OpenAI")
            }
        }
    }

    /// The model's reply. Only the fields every compatible server takes are sent, and to one on a computer
    /// also the switch that stops a reasoning model from thinking first: Qwen took 6 s instead of 2.
    func reply(to text: String, instructions: String, within timeout: Duration) async throws -> String {
        var fields: [String: Any] = ["messages": [["role": "system", "content": instructions], ["role": "user", "content": text]]]
        fields.merge(noThinking) { $1 }
        let message = try await turn(fields, within: timeout)
        guard let content = message["content"] as? String else { throw Failure.unreadable }
        return PostProcessor.dropThinking(content)
    }

    /// One request with `fields`, and the message the model answers with.
    func turn(_ fields: [String: Any], within timeout: Duration = .seconds(60)) async throws -> [String: Any] {
        guard let endpoint, isConfigured else { throw Failure.notConfigured }
        var request = URLRequest(url: endpoint, timeoutInterval: TimeInterval(timeout.components.seconds))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = key
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: fields.merging(["model": trimmedName, "stream": false]) { $1 })
        let (data, response) = try await send(request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let message = (try? JSONDecoder().decode(ServerError.self, from: data))?.error.message ?? ""
            throw Failure.server(code, String(message.prefix(200)))
        }
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let message = (object?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any] else { throw Failure.unreadable }
        awakeUntil = .now + Self.staysAwake
        return message
    }

    /// llama.cpp, vLLM and LM Studio read it; OpenAI would refuse an unknown field.
    private var noThinking: [String: Any] { isLocal ? ["chat_template_kwargs": ["enable_thinking": false]] : [:] }

    // MARK: Waking

    /// A server on a computer may unload its model when idle (llama-server's `--sleep-idle-seconds`), and the
    /// next request waits while it loads: 20 s for a 35B model, more than an answer is given.
    static let wakeTime: Duration = .seconds(60)
    /// How long after an answer it counts as awake; llama-server sleeps after 15 minutes by default.
    static let staysAwake: Duration = .seconds(5 * 60)
    @ObservationIgnored private var awakeUntil: ContinuousClock.Instant?
    @ObservationIgnored private var waking: Task<Bool, Never>?

    /// A cloud service is always awake; one on a computer, if it answered a moment ago.
    var isAwake: Bool { !isLocal || awakeUntil.map { ContinuousClock.now < $0 } == true }

    /// Asks for one token so the model is loaded before a question's time starts. Who calls meanwhile
    /// waits for the same request. False when the server does not answer within `wakeTime`.
    func wake() async -> Bool {
        if isAwake { return true }
        if let waking { return await waking.value }
        let fields: [String: Any] = ["messages": [["role": "user", "content": "hola"]], "max_tokens": 1]
        let ask = fields.merging(noThinking) { $1 }
        let task = Task { (try? await turn(ask, within: Self.wakeTime)) != nil }
        waking = task
        defer { waking = nil }
        return await task.value
    }

    nonisolated private struct ServerError: Decodable {
        struct Detail: Decodable { let message: String }
        let error: Detail
    }
}
