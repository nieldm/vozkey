#if DEBUG
import Foundation

/// A core for the Maestro flows, in Debug builds launched with `-VozKeyHcDemo`: hc connects to it
/// instead of a Mac. A shell and the Agente Lucía in a folder; each new Agente says a greeting on its screen,
/// is listed as idle and keeps the labels its sheet gives it, and every message sent gets an answer there.
final class HcDemoCore: HcLineStream {
    let lines: AsyncThrowingStream<String, Error>
    private let continuation: AsyncThrowingStream<String, Error>.Continuation
    /// The Agentes here, in order: their address, name and labels. Lucía waits uncalled.
    private var agents: [(address: String, name: String, labels: [String: String])] = [("t2", "lucia", ["voz": "Lucía"])]
    /// What was sent to each terminal, in order.
    private var said: [String: [String]] = [:]

    init() { (lines, continuation) = AsyncThrowingStream.makeStream() }

    static func connect(_: HcEndpoint, _: any SecretStore) async throws -> any HcLineStream { HcDemoCore() }

    private static let shell: [String: Any] = ["address": "t1", "state": "live", "name": "zsh", "labels": [String: String](),
                                               "cwd": "/Users/demo/Projects/vozkey"]

    private var terminals: [[String: Any]] {
        [Self.shell] + agents.map { ["address": $0.address, "state": "live", "name": $0.name, "labels": $0.labels,
                                     "cwd": "/Users/demo/Projects/vozkey", "status": ["state": "idle"],
                                     // Lucía's title names her task, as Claude Code's does; the new ones have none yet.
                                     "title": $0.address == "t2" ? "✳ Revisar los tests de la app" : ""] }
    }

    func send(_ line: String) async throws {
        let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] ?? [:]
        guard let id = json["id"] as? Int else { return }
        let params = json["params"] as? [String: Any] ?? [:]
        let address = params["terminal"] as? String ?? ""
        let result: Any
        switch json["method"] as? String {
        case "hello": result = ["generation": 1, "version": "demo", "core": ["id": "demo", "name": "mac"]]
        case "machine.list": result = ["machines": [Any]()]
        case "events.subscribe": result = ["seq": 1, "terminals": terminals]
        case "terminal.list": result = ["terminals": terminals, "machines": [Any]()]
        case "terminal.run":
            let name = (params["labels"] as? [String: String])?["voz"] ?? "Agente"
            agents.append(("t\(agents.count + 2)", name, ["voz": name, "origen": "vozkey"]))
            result = terminals.last ?? [:]
        case "terminal.kill", "terminal.rm":
            // «Despedir»: the Agente is gone from the list.
            agents.removeAll { $0.address == address }
            result = [String: Any]()
        case "terminal.label", "terminal.send", "terminal.put", "terminal.read":
            result = terminal(json["method"] as? String ?? "", address, params)
        default: result = [String: Any]()
        }
        let reply: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": result]
        continuation.yield(String(decoding: try JSONSerialization.data(withJSONObject: reply), as: UTF8.self))
    }

    /// What a terminal's method gives: its labels changed, a message said, a file put beside it, its screen.
    private func terminal(_ method: String, _ address: String, _ params: [String: Any]) -> Any {
        switch method {
        case "terminal.label": return label(address, params["labels"] as? [String: String] ?? [:])
        case "terminal.send":
            said[address, default: []].append(params["text"] as? String ?? "")
            return ["turn": said[address]?.count ?? 1, "status": "working"]
        case "terminal.put":
            let data = Data(base64Encoded: params["data"] as? String ?? "") ?? Data()
            return ["path": "/tmp/hc/\(address)/\(params["name"] as? String ?? "archivo")", "bytes": data.count]
        case "terminal.read":
            let agent = agents.first { $0.address == address }
            let name = agent?.labels["voz"] ?? agent?.name ?? "Agente"
            let answers = (said[address] ?? []).map { "❯ \($0)\n\n⏺ Entendido: «\($0)».\n\n" }.joined()
            return ["text": "⏺ Hola, soy \(name) y estoy listo.\n\n" + answers + "✻ Pensando…"]
        default: return [String: Any]()
        }
    }

    /// An empty value removes the label, as in hc.
    private func label(_ address: String, _ labels: [String: String]) -> [String: Any] {
        if let index = agents.firstIndex(where: { $0.address == address }) {
            for (key, value) in labels { agents[index].labels[key] = value.isEmpty ? nil : value }
        }
        return terminals.first { $0["address"] as? String == address } ?? [:]
    }

    func close() { continuation.finish() }
}
#endif
