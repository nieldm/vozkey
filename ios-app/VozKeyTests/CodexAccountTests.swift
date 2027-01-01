import Foundation
import Testing
@testable import VozKey

struct CodexAccountTests {
    /// A server that answers each path with the next of its replies.
    private final class FakeServer {
        var replies: [String: [(Int, String)]]
        var seen: [URLRequest] = []
        init(_ replies: [String: [(Int, String)]]) { self.replies = replies }

        func send(_ request: URLRequest) -> (Data, URLResponse) {
            seen.append(request)
            let path = request.url!.path()
            let (code, body) = replies[path]?.isEmpty == false ? replies[path]!.removeFirst() : (500, "{}")
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
    }

    private static func jwt(_ claims: [String: Any]) -> String {
        let payload = try! JSONSerialization.data(withJSONObject: claims).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "e30.\(payload).sig"
    }

    private static let idToken = jwt([
        "https://api.openai.com/auth": ["chatgpt_account_id": "acc-1", "chatgpt_plan_type": "plus"],
        "https://api.openai.com/profile": ["email": "a@b.c"],
    ])

    private static func tokenReply(access: String = "at-1", refresh: String? = "rt-1", expiresIn: Int = 3600) -> String {
        var object: [String: Any] = ["access_token": access, "expires_in": expiresIn, "id_token": idToken]
        if let refresh { object["refresh_token"] = refresh }
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func account(_ server: FakeServer, secrets: any SecretStore = InMemorySecretStore()) -> CodexAccount {
        CodexAccount(storage: InMemoryStorage(), secrets: secrets, send: { server.send($0) }, sleep: { _ in })
    }

    private static let stream = """
        event: response.created
        data: {"type":"response.created","response":{}}

        data: {"type":"response.output_text.delta","delta":"¿Qué tal "}

        data: {"type":"response.output_text.delta","delta":"el raid?"}

        data: {"type":"response.completed","response":{}}

        """

    private func signedIn(_ server: FakeServer, secrets: any SecretStore = InMemorySecretStore()) async throws -> CodexAccount {
        let code = #"{"device_auth_id":"d1","user_code":"ABCD-1234","interval":"5"}"#
        server.replies["/api/accounts/deviceauth/usercode", default: []].append((200, code))
        server.replies["/api/accounts/deviceauth/token", default: []].append((200, #"{"authorization_code":"ac","code_verifier":"v"}"#))
        server.replies["/oauth/token", default: []].append((200, Self.tokenReply()))
        let account = account(server, secrets: secrets)
        try await account.finishSignIn(try await account.requestCode())
        return account
    }

    @Test func signsInWithTheDeviceCode() async throws {
        let server = FakeServer([
            "/api/accounts/deviceauth/usercode": [(200, #"{"device_auth_id":"d1","user_code":"ABCD-1234","interval":"5"}"#)],
            "/api/accounts/deviceauth/token": [(403, "{}"), (404, "{}"), (200, #"{"authorization_code":"ac","code_verifier":"v"}"#)],
            "/oauth/token": [(200, Self.tokenReply())],
        ])
        let secrets = InMemorySecretStore()
        let account = account(server, secrets: secrets)
        let code = try await account.requestCode()
        #expect(code.userCode == "ABCD-1234")
        #expect(code.interval == .seconds(8))
        try await account.finishSignIn(code)

        #expect(account.tokens?.access == "at-1")
        #expect(account.tokens?.accountID == "acc-1")
        #expect(account.tokens?.email == "a@b.c")
        #expect(account.tokens?.plan == "plus")
        let exchange = String(decoding: server.seen.last!.httpBody!, as: UTF8.self)
        #expect(exchange.contains("grant_type=authorization_code"))
        #expect(exchange.contains("code_verifier=v"))
        #expect(exchange.contains("redirect_uri=https%3A%2F%2Fauth.openai.com%2Fdeviceauth%2Fcallback"))
        // Kept across launches, in the secrets only.
        #expect(CodexAccount(storage: InMemoryStorage(), secrets: secrets).tokens == account.tokens)
    }

    @Test func asksTheBackendAsTheAccount() async throws {
        let server = FakeServer(["/backend-api/codex/responses": [(200, Self.stream)]])
        let account = try await signedIn(server)
        account.model = "gpt-test"
        #expect(try await account.reply(to: "que tal el raid", instructions: "corrige", within: .seconds(5)) == "¿Qué tal el raid?")

        let request = try #require(server.seen.last)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer at-1")
        #expect(request.value(forHTTPHeaderField: "chatgpt-account-id") == "acc-1")
        let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        #expect(body["model"] as? String == "gpt-test")
        #expect(body["instructions"] as? String == "corrige")
        #expect(body["store"] as? Bool == false)
        #expect(body["stream"] as? Bool == true)
    }

    @Test func withoutAChosenModelTakesTheFirstListed() async throws {
        let models = #"{"models":[{"slug":"hidden","visibility":"hide"},{"slug":"gpt-a","visibility":"list"},"#
            + #"{"slug":"gpt-b","visibility":"list"}]}"#
        let server = FakeServer([
            "/backend-api/codex/models": [(200, models)],
            "/backend-api/codex/responses": [(200, Self.stream)],
        ])
        let account = try await signedIn(server)
        _ = try await account.reply(to: "a", instructions: "b", within: .seconds(5))
        #expect(account.models == ["gpt-a", "gpt-b"])
        let body = try #require(try JSONSerialization.jsonObject(with: server.seen.last!.httpBody!) as? [String: Any])
        #expect(body["model"] as? String == "gpt-a")
    }

    @Test func anEndingTokenIsRenewedFirst() async throws {
        let server = FakeServer([
            "/oauth/token": [(200, Self.tokenReply(expiresIn: 30)), (200, Self.tokenReply(access: "at-2", refresh: nil))],
            "/backend-api/codex/responses": [(200, Self.stream)],
        ])
        server.replies["/api/accounts/deviceauth/usercode"] = [(200, #"{"device_auth_id":"d1","user_code":"X"}"#)]
        server.replies["/api/accounts/deviceauth/token"] = [(200, #"{"authorization_code":"ac","code_verifier":"v"}"#)]
        let account = account(server)
        try await account.finishSignIn(try await account.requestCode())
        account.model = "m"
        _ = try await account.reply(to: "a", instructions: "b", within: .seconds(5))

        #expect(server.seen.last?.value(forHTTPHeaderField: "Authorization") == "Bearer at-2")
        #expect(account.tokens?.refresh == "rt-1")
        #expect(account.tokens?.accountID == "acc-1")
        let refresh = String(decoding: server.seen[server.seen.count - 2].httpBody!, as: UTF8.self)
        #expect(refresh.contains("grant_type=refresh_token"))
        #expect(refresh.contains("refresh_token=rt-1"))
    }

    @Test func aRefusedRenewalSignsOut() async throws {
        let server = FakeServer(["/oauth/token": [(200, Self.tokenReply(expiresIn: 30)), (401, #"{"error":"invalid_grant"}"#)]])
        server.replies["/api/accounts/deviceauth/usercode"] = [(200, #"{"device_auth_id":"d1","user_code":"X"}"#)]
        server.replies["/api/accounts/deviceauth/token"] = [(200, #"{"authorization_code":"ac","code_verifier":"v"}"#)]
        let account = account(server)
        try await account.finishSignIn(try await account.requestCode())
        await #expect(throws: CodexAccount.Failure.signedOut) {
            try await account.reply(to: "a", instructions: "b", within: .seconds(5))
        }
        #expect(!account.isSignedIn)
    }

    @Test func aBackendErrorSaysWhy() async throws {
        let server = FakeServer(["/backend-api/codex/responses": [(400, #"{"detail":"The 'x' model is not supported"}"#)]])
        let account = try await signedIn(server)
        account.model = "x"
        await #expect(throws: CodexAccount.Failure.server(400, "The 'x' model is not supported")) {
            try await account.reply(to: "a", instructions: "b", within: .seconds(5))
        }
    }

    @Test func aFailedStreamSaysWhy() {
        let data = Data(#"data: {"type":"response.failed","response":{"error":{"message":"limit reached"}}}"#.utf8)
        #expect(throws: CodexAccount.Failure.server(0, "limit reached")) { try CodexAccount.text(ofStream: data) }
    }

    @Test func pulirUsesItAlsoInTheBackground() async throws {
        let server = FakeServer(["/backend-api/codex/responses": [(200, Self.stream)]])
        let codex = CodexAccount(storage: InMemoryStorage(), secrets: InMemorySecretStore(), send: { server.send($0) }, sleep: { _ in })
        let post = PostProcessor(storage: InMemoryStorage(), codex: codex, inFront: { false })
        post.enabled = true
        post.model = .codex
        #expect(post.runnable == .codex)
        #expect(post.unavailableReason != nil)
        #expect(await post.process("que tal el raid", abbreviations: []) == "que tal el raid")

        server.replies["/api/accounts/deviceauth/usercode"] = [(200, #"{"device_auth_id":"d1","user_code":"X"}"#)]
        server.replies["/api/accounts/deviceauth/token"] = [(200, #"{"authorization_code":"ac","code_verifier":"v"}"#)]
        server.replies["/oauth/token"] = [(200, Self.tokenReply())]
        try await codex.finishSignIn(try await codex.requestCode())
        codex.model = "m"
        #expect(post.unavailableReason == nil)
        #expect(await post.process("que tal el raid", abbreviations: []) == "¿Qué tal el raid?")
    }

    @Test func theAyudanteAsksCodexWithoutTools() {
        #expect(!PolishModel.codex.takesTools)
        #expect(PolishModel.codex.isRemote && !PolishModel.codex.needsGPU)
    }
}
