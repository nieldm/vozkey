import Foundation

/// A connection to `hc connect`: one JSON message per line each way. SSH in the app, a fake in tests.
protocol HcLineStream: AnyObject {
    /// The lines received, without their newline. It finishes when the connection closes.
    var lines: AsyncThrowingStream<String, Error> { get }
    /// Sends one line; the newline is added.
    func send(_ line: String) async throws
    func close()
}

/// Cuts received bytes into lines; a line may arrive in pieces.
nonisolated struct LineSplitter {
    private var pending = Data()

    mutating func append(_ data: Data) -> [String] {
        pending.append(data)
        var lines: [String] = []
        while let end = pending.firstIndex(of: 0x0A) {
            let line = pending[pending.startIndex..<end]
            pending.removeSubrange(pending.startIndex...end)
            var text = String(decoding: line, as: UTF8.self)
            if text.hasSuffix("\r") { text.removeLast() }
            lines.append(text)
        }
        return lines
    }
}

enum HcError: LocalizedError, Equatable {
    /// The core answered with an error; `kind` is its stable `data.kind` (not_found, blocked…).
    case rpc(kind: String, message: String)
    case closed
    case notConfigured
    case hostKeyChanged
    /// The shell ended before `hello`: no `hc` on the Mac.
    case hcNotFound
    case unknownTerminal(String)
    /// The terminal of a resumed Agente closed as it started: its conversation is gone.
    case notResumed(String)

    var errorDescription: String? {
        switch self {
        case .rpc(kind: "machine_unknown", _): String(localized: "Esa máquina ya no está conectada a hc")
        case .rpc(let kind, let message): String(localized: "hc respondió: \(kind.isEmpty ? message : kind)")
        case .closed: String(localized: "Se cortó la conexión con hc")
        case .notConfigured: String(localized: "Falta el Mac de hc en Ajustes > Plugins")
        case .hostKeyChanged: String(localized: "La huella del Mac cambió: no me conecto")
        case .hcNotFound: String(localized: "El Mac no tiene hc")
        case .unknownTerminal(let name): String(localized: "No encuentro la terminal «\(name)»")
        case .notResumed(let name): String(localized: "No se pudo retomar a \(name): su terminal se cerró")
        }
    }
}

/// JSON-RPC 2.0 over an `HcLineStream`: numbered calls matched to their answers, and the
/// notifications (`event`, `heartbeat`) apart. Lines that are not JSON (a shell's greeting) are skipped.
final class HcClient {
    private let stream: any HcLineStream
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    private var reader: Task<Void, Never>?
    private var finished = false
    private let notificationsContinuation: AsyncStream<(method: String, params: Data)>.Continuation
    /// Notifications in order, as their method and raw params. It finishes with the connection.
    let notifications: AsyncStream<(method: String, params: Data)>

    init(stream: any HcLineStream) {
        self.stream = stream
        (notifications, notificationsContinuation) = AsyncStream.makeStream()
        reader = Task { [weak self] in
            do {
                for try await line in stream.lines { self?.receive(line) }
            } catch {}
            self?.finish()
        }
    }

    /// Calls `method` and decodes its `result`. An error answer throws `HcError.rpc`.
    func call<Result: Decodable>(_ method: String, _ params: some Encodable, as: Result.Type = Result.self) async throws -> Result {
        guard !finished else { throw HcError.closed }
        let id = nextID
        nextID += 1
        let line = String(decoding: try JSONEncoder().encode(Request(id: id, method: method, params: params)), as: UTF8.self)
        let data = try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            Task {
                do { try await stream.send(line) } catch { fail(id, error) }
            }
        }
        return try JSONDecoder().decode(Response<Result>.self, from: data).result
    }

    func close() {
        stream.close()
        finish()
    }

    private func receive(_ line: String) {
        let data = Data(line.utf8)
        guard let head = try? JSONDecoder().decode(Head.self, from: data) else { return }
        if let id = head.id, let continuation = pending.removeValue(forKey: id) {
            if let error = head.error {
                continuation.resume(throwing: HcError.rpc(kind: error.data?.kind ?? "", message: error.message))
            } else {
                continuation.resume(returning: data)
            }
        } else if let method = head.method, head.id == nil {
            let params = (try? JSONDecoder().decode(Params.self, from: data))?.params ?? Data("{}".utf8)
            notificationsContinuation.yield((method, params))
        }
    }

    private func fail(_ id: Int, _ error: Error) {
        pending.removeValue(forKey: id)?.resume(throwing: error)
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        reader?.cancel()
        for continuation in pending.values { continuation.resume(throwing: HcError.closed) }
        pending = [:]
        notificationsContinuation.finish()
    }

    private struct Request<P: Encodable>: Encodable {
        var jsonrpc = "2.0"
        let id: Int
        let method: String
        let params: P
    }

    private struct Response<R: Decodable>: Decodable {
        let result: R
    }

    private struct Head: Decodable {
        struct RPCError: Decodable {
            struct Details: Decodable { let kind: String? }
            let message: String
            let data: Details?
        }
        let id: Int?
        let method: String?
        let error: RPCError?
    }

    /// The raw `params` of a notification, decoded later by its method.
    private struct Params: Decodable {
        let params: Data

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let value = try container.decode(JSONValue.self, forKey: .params)
            params = try JSONEncoder().encode(value)
        }

        private enum CodingKeys: String, CodingKey { case params }
    }
}

/// Any JSON value, to carry `params` through untouched.
private enum JSONValue: Codable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}
