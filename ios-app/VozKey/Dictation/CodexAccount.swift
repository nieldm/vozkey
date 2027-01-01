import Foundation
import Observation

/// A ChatGPT account signed in as Codex signs in, used as a Pulir model without an API key.
/// The sign-in is OpenAI's device code: the phone shows a code, the user types it at
/// auth.openai.com/codex/device, and the tokens come back here. Requests go to the Codex backend
/// (chatgpt.com/backend-api/codex, OpenAI's Responses API). It is how Codex and other tools sign in,
/// not an API OpenAI documents for apps, so it may change.
@Observable
final class CodexAccount {
    static let shared = CodexAccount()
    private static let modelKey = StorageKey("VozKeyCodex.model", default: "")
    private static let tokensName = "tokens"

    /// Codex's own client id at auth.openai.com.
    static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    static let verificationURL = URL(string: "https://auth.openai.com/codex/device")!
    private static let auth = URL(string: "https://auth.openai.com")!
    private static let backend = URL(string: "https://chatgpt.com/backend-api/codex")!
    /// The Codex version the model list is asked for; the backend lists the models that version knows.
    static let clientVersion = "0.179.0"

    /// The model's name at Codex, as the list gives it; empty takes the first one listed.
    var model: String { didSet { storage[Self.modelKey] = model } }
    private(set) var tokens: Tokens?
    /// The models this account may use, once asked.
    private(set) var models: [String] = []

    @ObservationIgnored private let storage: any SettingsStorage
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let send: (URLRequest) async throws -> (Data, URLResponse)
    @ObservationIgnored private let sleep: (Duration) async throws -> Void

    init(storage: any SettingsStorage = UserDefaultsStorage.app,
         secrets: any SecretStore = KeychainSecretStore(namespace: "codex"),
         send: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) },
         sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.storage = storage
        self.secrets = secrets
        self.send = send
        self.sleep = sleep
        model = storage[Self.modelKey]
        tokens = (try? secrets.read(Self.tokensName)).flatMap { try? JSONDecoder().decode(Tokens.self, from: $0) }
    }

    var isSignedIn: Bool { tokens != nil }

    nonisolated struct Tokens: Codable, Equatable {
        var access: String
        var refresh: String
        var expires: Date
        var accountID: String?
        var email: String?
        var plan: String?
    }

    enum Failure: LocalizedError, Equatable {
        case signedOut
        case server(Int, String)
        case unreadable
        case timedOut

        var errorDescription: String? {
            switch self {
            case .signedOut: String(localized: "Conecta tu cuenta de Codex")
            case .server(let code, let message): message.isEmpty ? String(localized: "Codex respondió \(code)") : "\(code): \(message)"
            case .unreadable: String(localized: "Codex no respondió como se esperaba")
            case .timedOut: String(localized: "Se acabó el tiempo para escribir el código")
            }
        }
    }

    // MARK: Sign-in

    nonisolated struct DeviceCode: Equatable {
        let id: String
        /// What the user types at `verificationURL`.
        let userCode: String
        let interval: Duration
    }

    /// Step one: a code to type at `verificationURL`.
    func requestCode() async throws -> DeviceCode {
        let object = try await post(Self.auth.appending(path: "api/accounts/deviceauth/usercode"),
                                    json: ["client_id": Self.clientID])
        guard let id = object["device_auth_id"] as? String, let code = object["user_code"] as? String else { throw Failure.unreadable }
        let seconds = (object["interval"] as? Int) ?? Int(object["interval"] as? String ?? "") ?? 5
        return DeviceCode(id: id, userCode: code, interval: .seconds(seconds + 3))
    }

    /// Step two: waits until the code is typed (about 15 minutes at most), then keeps the tokens.
    func finishSignIn(_ code: DeviceCode) async throws {
        for attempt in 0..<120 {
            try await sleep(attempt == 0 ? min(code.interval, .seconds(5)) : code.interval)
            let (data, status) = try await request(Self.auth.appending(path: "api/accounts/deviceauth/token"),
                                                   json: ["device_auth_id": code.id, "user_code": code.userCode])
            // Not typed yet.
            if status == 403 || status == 404 { continue }
            let object = try Self.object(data, code: status)
            guard let authorization = object["authorization_code"] as? String,
                  let verifier = object["code_verifier"] as? String else { throw Failure.unreadable }
            try await exchange(["grant_type": "authorization_code", "client_id": Self.clientID, "code": authorization,
                                "code_verifier": verifier,
                                "redirect_uri": Self.auth.appending(path: "deviceauth/callback").absoluteString])
            return
        }
        throw Failure.timedOut
    }

    func signOut() {
        try? secrets.delete(Self.tokensName)
        tokens = nil
        models = []
    }

    /// A token response → saved `tokens`. A refresh may leave out what does not change.
    private func exchange(_ form: [String: String]) async throws {
        var request = URLRequest(url: Self.auth.appending(path: "oauth/token"), timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encode = { (text: String) in text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text }
        request.httpBody = Data(form.sorted { $0.key < $1.key }.map { "\(encode($0.key))=\(encode($0.value))" }.joined(separator: "&").utf8)
        let (data, response) = try await send(request)
        let object = try Self.object(data, code: (response as? HTTPURLResponse)?.statusCode ?? 0)
        guard let access = object["access_token"] as? String, let seconds = object["expires_in"] as? Double else { throw Failure.unreadable }
        let refresh = object["refresh_token"] as? String ?? tokens?.refresh
        guard let refresh else { throw Failure.unreadable }
        let claims = Self.claims(object["id_token"] as? String).merging(Self.claims(access)) { old, _ in old }
        let auth = claims["https://api.openai.com/auth"] as? [String: Any]
        let profile = claims["https://api.openai.com/profile"] as? [String: Any]
        let fresh = Tokens(access: access, refresh: refresh, expires: .now.addingTimeInterval(seconds),
                           accountID: auth?["chatgpt_account_id"] as? String ?? tokens?.accountID,
                           email: profile?["email"] as? String ?? tokens?.email,
                           plan: auth?["chatgpt_plan_type"] as? String ?? tokens?.plan)
        try secrets.write(try JSONEncoder().encode(fresh), for: Self.tokensName)
        tokens = fresh
    }

    /// The access token, renewed when it ends within a minute.
    private func accessTokens() async throws -> Tokens {
        guard let tokens else { throw Failure.signedOut }
        if tokens.expires.timeIntervalSinceNow > 60 { return tokens }
        do {
            try await exchange(["grant_type": "refresh_token", "client_id": Self.clientID, "refresh_token": tokens.refresh])
        } catch Failure.server(let code, _) where code == 400 || code == 401 {
            // The session was ended elsewhere: sign in again.
            signOut()
            throw Failure.signedOut
        }
        guard let renewed = self.tokens else { throw Failure.signedOut }
        return renewed
    }

    /// The payload of a JWT, without checking it: only to read the account it belongs to.
    nonisolated static func claims(_ token: String?) -> [String: Any] {
        let parts = token?.split(separator: ".") ?? []
        guard parts.count == 3 else { return [:] }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    // MARK: Requests

    private func backendRequest(_ url: URL, timeout: Duration) async throws -> URLRequest {
        let tokens = try await accessTokens()
        var request = URLRequest(url: url, timeoutInterval: TimeInterval(timeout.components.seconds))
        request.setValue("Bearer \(tokens.access)", forHTTPHeaderField: "Authorization")
        if let account = tokens.accountID { request.setValue(account, forHTTPHeaderField: "chatgpt-account-id") }
        request.setValue("vozkey", forHTTPHeaderField: "originator")
        return request
    }

    /// The models this account may use, as Codex lists them.
    @discardableResult
    func loadModels() async throws -> [String] {
        var components = URLComponents(url: Self.backend.appending(path: "models"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "client_version", value: Self.clientVersion)]
        let request = try await backendRequest(components.url!, timeout: .seconds(15))
        let (data, response) = try await send(request)
        let object = try Self.object(data, code: (response as? HTTPURLResponse)?.statusCode ?? 0)
        let listed = (object["models"] as? [[String: Any]] ?? []).filter { $0["visibility"] as? String == "list" }
        models = listed.compactMap { $0["slug"] as? String }
        return models
    }

    /// The model asked: the chosen one, or the first listed.
    private func chosenModel() async throws -> String {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        guard let first = try await (models.isEmpty ? loadModels() : models).first else { throw Failure.unreadable }
        return first
    }

    /// The model's reply, with little reasoning: a correction needs none.
    func reply(to text: String, instructions: String, within timeout: Duration) async throws -> String {
        var request = try await backendRequest(Self.backend.appending(path: "responses"), timeout: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let body: [String: Any] = [
            "model": try await chosenModel(), "instructions": instructions,
            "input": [["role": "user", "content": [["type": "input_text", "text": text]]]],
            // The backend only streams; the whole stream is read at once.
            "store": false, "stream": true, "reasoning": ["effort": "low"],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await send(request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw Self.failure(data, code: code) }
        return PostProcessor.dropThinking(try Self.text(ofStream: data))
    }

    /// The text of a Responses stream: its deltas, or the finished response when there are none.
    nonisolated static func text(ofStream data: Data) throws -> String {
        var text = ""
        var finished: String?
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) where line.hasPrefix("data:") {
            guard let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { continue }
            switch event["type"] as? String {
            case "response.output_text.delta": text += event["delta"] as? String ?? ""
            case "response.output_text.done": finished = event["text"] as? String
            case "response.failed", "error":
                let error = (event["response"] as? [String: Any])?["error"] as? [String: Any] ?? event["error"] as? [String: Any]
                throw Failure.server(0, error?["message"] as? String ?? "")
            default: break
            }
        }
        if let finished, text.isEmpty { return finished }
        guard !text.isEmpty else { throw Failure.unreadable }
        return text
    }

    private func post(_ url: URL, json: [String: String]) async throws -> [String: Any] {
        let (data, code) = try await request(url, json: json)
        return try Self.object(data, code: code)
    }

    private func request(_ url: URL, json: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: json)
        let (data, response) = try await send(request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    nonisolated private static func object(_ data: Data, code: Int) throws -> [String: Any] {
        guard (200..<300).contains(code) else { throw failure(data, code: code) }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadable }
        return object
    }

    /// OpenAI's errors come as `{"error":{"message"}}`, `{"error":"…","error_description"}` or `{"detail"}`.
    nonisolated private static func failure(_ data: Data, code: Int) -> Failure {
        let object = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let message = (object["error"] as? [String: Any])?["message"] as? String
            ?? object["error_description"] as? String ?? object["detail"] as? String ?? object["error"] as? String ?? ""
        return .server(code, String(message.prefix(200)))
    }
}
