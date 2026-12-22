import CryptoKit
import Foundation
import Testing
@testable import VozKey

/// `hc connect` played by the test: the lines the client sent, and lines pushed back.
final class FakeLineStream: HcLineStream {
    let lines: AsyncThrowingStream<String, Error>
    private let continuation: AsyncThrowingStream<String, Error>.Continuation
    private(set) var sent: [String] = []
    /// Answers each sent line, if it returns one.
    var reply: (String) -> [String] = { _ in [] }

    init() { (lines, continuation) = AsyncThrowingStream.makeStream() }

    func send(_ line: String) async throws {
        sent.append(line)
        for answer in reply(line) { push(answer) }
    }

    func push(_ line: String) { continuation.yield(line) }
    func close() { continuation.finish() }

    /// The `method` and `id` of a sent request.
    static func request(_ line: String) -> (method: String, id: Int, params: [String: Any]) {
        let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] ?? [:]
        return (json["method"] as? String ?? "", json["id"] as? Int ?? 0, json["params"] as? [String: Any] ?? [:])
    }
}

/// JSON-RPC framing over the line stream, the SSH key and the host-key pins.
@MainActor
struct HcClientTests {
    @Test func callsAreNumberedAndMatchedToTheirAnswersInAnyOrder() async throws {
        let stream = FakeLineStream()
        let client = HcClient(stream: stream)
        let first = Task { try await client.call("terminal.read", HcParams.Read(terminal: "t1"), as: HcRead.self) }
        let second = Task { try await client.call("terminal.read", HcParams.Read(terminal: "t2"), as: HcRead.self) }
        while stream.sent.count < 2 { await Task.yield() }
        let ids = stream.sent.map { FakeLineStream.request($0) }
        #expect(Set(ids.map(\.id)).count == 2)
        #expect(stream.sent.allSatisfy { $0.contains(#""jsonrpc":"2.0""#) && !$0.contains("\n") })
        for request in ids.reversed() {
            let terminal = request.params["terminal"] as? String ?? ""
            stream.push(#"{"jsonrpc":"2.0","id":\#(request.id),"result":{"text":"\#(terminal)","complete":true,"how":"screen"}}"#)
        }
        #expect(try await first.value.text == "t1")
        #expect(try await second.value.text == "t2")
    }

    @Test func anErrorAnswerThrowsItsKind() async {
        let stream = FakeLineStream()
        stream.reply = { line in
            [#"{"jsonrpc":"2.0","id":\#(FakeLineStream.request(line).id),"error":{"code":-32000,"message":"not_found","data":{"kind":"not_found"}}}"#]
        }
        let client = HcClient(stream: stream)
        await #expect(throws: HcError.rpc(kind: "not_found", message: "not_found")) {
            let _: HcRead = try await client.call("terminal.read", HcParams.Read(terminal: "t9"))
        }
    }

    @Test func notificationsAndNoiseStayOutOfTheAnswers() async throws {
        let stream = FakeLineStream()
        stream.reply = { line in
            ["Last login: Mon", #"{"jsonrpc":"2.0","method":"heartbeat","params":{"seq":3}}"#,
             #"{"jsonrpc":"2.0","id":\#(FakeLineStream.request(line).id),"result":{"generation":1,"version":"0.1.23","core":{"id":"x","name":"occulus"}}}"#]
        }
        let client = HcClient(stream: stream)
        let hello: HcHello = try await client.call("hello", HcParams.Hello())
        #expect(hello.core.name == "occulus")
        var iterator = client.notifications.makeAsyncIterator()
        let note = try #require(await iterator.next())
        #expect(note.method == "heartbeat")
        #expect(String(decoding: note.params, as: UTF8.self).contains("3"))
    }

    @Test func aClosedConnectionFailsWhatIsPending() async {
        let stream = FakeLineStream()
        let client = HcClient(stream: stream)
        let list = Task { try await client.call("terminal.list", HcParams.Empty(), as: HcList.self) }
        while stream.sent.isEmpty { await Task.yield() }
        stream.close()
        await #expect(throws: HcError.closed) { _ = try await list.value }
    }

    @Test func linesArriveInPieces() {
        var splitter = LineSplitter()
        #expect(splitter.append(Data("{\"a\":".utf8)).isEmpty)
        #expect(splitter.append(Data("1}\r\n{\"b\"".utf8)) == ["{\"a\":1}"])
        #expect(splitter.append(Data(":2}\n".utf8)) == ["{\"b\":2}"])
    }

    @Test func theKeyIsMadeOnceAndShownInOpenSSHFormat() throws {
        let secrets = InMemorySecretStore()
        let key = try HcKey.load(from: secrets)
        #expect(try HcKey.load(from: secrets).rawRepresentation == key.rawRepresentation)
        let line = HcKey.openSSH(key.publicKey)
        let parts = line.split(separator: " ")
        #expect(parts.count == 3 && parts[0] == "ssh-ed25519" && parts[2] == "VozKey")
        let blob = try #require(Data(base64Encoded: String(parts[1])))
        #expect(blob.count == 4 + 11 + 4 + 32)
        #expect(blob.suffix(32) == key.publicKey.rawRepresentation)
        #expect(blob.prefix(4) == Data([0, 0, 0, 11]))
    }

    @Test func theFirstHostKeyIsKeptAndAnotherIsRefused() throws {
        let pins = HostKeyPins(secrets: InMemorySecretStore())
        #expect(try pins.check("ssh-ed25519 AAAA", host: "Mac.local", port: 22) == .new)
        #expect(try pins.check("ssh-ed25519 AAAA", host: "mac.local", port: 22) == .known)
        #expect(try pins.check("ssh-ed25519 BBBB", host: "mac.local", port: 22) == .changed)
        #expect(pins.pinned(host: "mac.local", port: 22) == "ssh-ed25519 AAAA")
        #expect(try pins.check("ssh-ed25519 BBBB", host: "mac.local", port: 2222) == .new)
        try pins.forget(host: "mac.local", port: 22)
        #expect(try pins.check("ssh-ed25519 BBBB", host: "mac.local", port: 22) == .new)
    }
}
