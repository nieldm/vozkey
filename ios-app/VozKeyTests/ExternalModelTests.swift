import Foundation
import Testing
@testable import VozKey

struct ExternalModelTests {
    private func model(_ secrets: any SecretStore = InMemorySecretStore(), code: Int = 200, body: String = "{}",
                       seen: @escaping (URLRequest) -> Void = { _ in }) -> ExternalModel {
        let model = ExternalModel(storage: InMemoryStorage(), secrets: secrets) { request in
            seen(request)
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        }
        model.address = "https://api.example.com/v1"
        model.name = "tiny"
        return model
    }

    @Test(arguments: [
        ("https://api.openai.com/v1", "https://api.openai.com/v1/chat/completions"),
        ("https://openrouter.ai/api/v1/", "https://openrouter.ai/api/v1/chat/completions"),
        ("api.example.com", "https://api.example.com/v1/chat/completions"),
        ("mac.local:11434", "http://mac.local:11434/v1/chat/completions"),
        ("192.168.1.20:1234/v1", "http://192.168.1.20:1234/v1/chat/completions"),
        ("100.64.0.1:8080", "http://100.64.0.1:8080/v1/chat/completions"),
        ("https://x.dev/v1/chat/completions", "https://x.dev/v1/chat/completions"),
    ])
    func theAddressBecomesTheChatEndpoint(_ address: String, _ url: String) {
        #expect(ExternalModel.endpoint(address)?.absoluteString == url)
    }

    @Test(arguments: ["", "  ", "ftp://x.dev", "https://"])
    func otherAddressesAreNone(_ address: String) { #expect(ExternalModel.endpoint(address) == nil) }

    @Test func asksWithTheKeyAndReadsTheAnswer() async throws {
        var request: URLRequest?
        let model = model(body: #"{"choices":[{"message":{"role":"assistant","content":"<think>x</think> Hola "}}]}"#) { request = $0 }
        try model.saveKey(" sk-1 ")
        #expect(try await model.reply(to: "di hola", instructions: "breve", within: .seconds(5)) == "Hola")
        #expect(request?.value(forHTTPHeaderField: "Authorization") == "Bearer sk-1")
        let body = try #require(try JSONSerialization.jsonObject(with: request?.httpBody ?? Data()) as? [String: Any])
        #expect(body["model"] as? String == "tiny")
        #expect((body["messages"] as? [[String: String]])?.map { $0["role"] } == ["system", "user"])
    }

    @Test func theKeyIsNotSentToAnotherServer() async throws {
        var request: URLRequest?
        let model = model(body: #"{"choices":[{"message":{"content":"ok"}}]}"#) { request = $0 }
        try model.saveKey("sk-1")
        model.address = "https://other.example.com/v1"
        _ = try await model.reply(to: "a", instructions: "b", within: .seconds(5))
        #expect(request?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func aServerErrorSaysWhy() async {
        let model = model(code: 401, body: #"{"error":{"message":"bad key"}}"#)
        await #expect(throws: ExternalModel.Failure.server(401, "bad key")) {
            try await model.reply(to: "a", instructions: "b", within: .seconds(5))
        }
    }

    @Test func aServerOnAComputerIsWokenOnceAndAskedNotToThink() async throws {
        var requests: [URLRequest] = []
        let model = model(body: #"{"choices":[{"message":{"content":"ok"}}]}"#) { requests.append($0) }
        model.address = "100.64.0.1:8080"
        #expect(!model.isAwake)
        #expect(await model.wake())
        #expect(model.isAwake)
        #expect(await model.wake())
        _ = try await model.reply(to: "a", instructions: "b", within: .seconds(5))
        let bodies = try requests.map { try #require(try JSONSerialization.jsonObject(with: $0.httpBody ?? Data()) as? [String: Any]) }
        #expect(bodies.count == 2)
        #expect(bodies[0]["max_tokens"] as? Int == 1)
        #expect(bodies.allSatisfy { ($0["chat_template_kwargs"] as? [String: Bool])?["enable_thinking"] == false })
    }

    @Test func aServerThatDoesNotAnswerStaysAsleep() async {
        let model = model(code: 503)
        model.address = "mac.local:8080"
        #expect(await model.wake() == false)
        #expect(!model.isAwake)
    }

    @Test func aCloudServiceIsAwakeAndGetsOnlyTheCommonFields() async throws {
        var request: URLRequest?
        let model = model(body: #"{"choices":[{"message":{"content":"ok"}}]}"#) { request = $0 }
        #expect(model.isAwake)
        #expect(await model.wake())
        #expect(request == nil)
        _ = try await model.reply(to: "a", instructions: "b", within: .seconds(5))
        let body = try #require(try JSONSerialization.jsonObject(with: request?.httpBody ?? Data()) as? [String: Any])
        #expect(Set(body.keys) == ["model", "messages", "stream"])
    }

    @Test func pulirUsesItAlsoInTheBackground() async {
        let external = model(body: #"{"choices":[{"message":{"content":"¿Qué tal el raid?"}}]}"#)
        let post = PostProcessor(storage: InMemoryStorage(), external: external, inFront: { false })
        post.enabled = true
        post.model = .external
        #expect(post.runnable == .external)
        #expect(post.unavailableReason == nil)
        #expect(await post.process("que tal el raid", abbreviations: []) == "¿Qué tal el raid?")
        external.name = ""
        #expect(post.unavailableReason != nil)
        #expect(await post.process("que tal el raid", abbreviations: []) == "que tal el raid")
    }
}

struct HcBriefTests {
    private let task = "Mira por qué la isla va lenta, no toques el firmware y propónme opciones antes de cambiar nada de nada"

    @Test func onlyLongTasksGoThroughTheModel() {
        #expect(HcBrief.needsModel(task))
        #expect(!HcBrief.needsModel("Revisar el issue 67"))
    }

    @Test func theUsersWordsAlwaysGo() {
        let message = HcBrief.message("- Objetivo: la isla.", task: task, english: false)
        #expect(message.hasPrefix("Encargo\n- Objetivo: la isla."))
        #expect(message.hasSuffix(task))
        #expect(HcBrief.message(nil, task: task, english: false) == task)
        #expect(HcBrief.message(String(repeating: "x", count: 5_000), task: task, english: false) == task)
    }

    @Test func thePluginPreparesWithItsPrompt() async {
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in FakeLineStream() }
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        var asked: [String] = []
        registry.outputs = PluginOutputs(locale: { Locale(identifier: "es_ES") }, prepare: { asked.append($1); return "Objetivo: \($0.count)" })
        registry.setActive(plugin.id, true)
        #expect(await plugin.firstMessage(for: task).hasPrefix("Encargo\nObjetivo: "))
        #expect(asked == [HcBrief.spanishPrompt])
        #expect(await plugin.firstMessage(for: "Revisar el issue") == "Revisar el issue")
        plugin.prepares = false
        #expect(await plugin.firstMessage(for: task) == task)
        #expect(asked.count == 1)
        withExtendedLifetime(registry) {}
    }
}
