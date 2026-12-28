#if DEBUG
import Foundation

/// A core for the Maestro flows, in Debug builds launched with `-VozKeyHcDemo`: hc connects to it
/// instead of a Mac. One Terminal in a folder, and each new Agente says a greeting on its screen.
final class HcDemoCore: HcLineStream {
    let lines: AsyncThrowingStream<String, Error>
    private let continuation: AsyncThrowingStream<String, Error>.Continuation
    private var names: [String: String] = [:]

    init() { (lines, continuation) = AsyncThrowingStream.makeStream() }

    static func connect(_: HcEndpoint, _: any SecretStore) async throws -> any HcLineStream { HcDemoCore() }

    private static let shell = #"{"address":"t1","state":"live","name":"zsh","labels":{},"cwd":"/Users/demo/Projects/vozkey"}"#

    func send(_ line: String) async throws {
        let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] ?? [:]
        guard let id = json["id"] as? Int else { return }
        let params = json["params"] as? [String: Any] ?? [:]
        let result: String
        switch json["method"] as? String {
        case "hello": result = #"{"generation":1,"version":"demo","core":{"id":"demo","name":"mac"}}"#
        case "machine.list": result = #"{"machines":[]}"#
        case "events.subscribe": result = #"{"seq":1,"terminals":[\#(Self.shell)]}"#
        case "terminal.list": result = #"{"terminals":[\#(Self.shell)],"machines":[]}"#
        case "terminal.run":
            let address = "t\(names.count + 2)"
            let name = (params["labels"] as? [String: String])?["voz"] ?? "Agente"
            names[address] = name
            result = #"{"address":"\#(address)","state":"live","name":"\#(name)","labels":{"voz":"\#(name)","origen":"vozkey"}}"#
        case "terminal.read":
            let name = names[params["terminal"] as? String ?? ""] ?? "Agente"
            let screen = "⏺ Hola, soy \(name) y estoy listo.\n\n✻ Pensando…"
            let text = String(data: try JSONEncoder().encode(screen), encoding: .utf8) ?? "\"\""
            result = #"{"text":\#(text)}"#
        default: result = "{}"
        }
        continuation.yield(#"{"jsonrpc":"2.0","id":\#(id),"result":\#(result)}"#)
    }

    func close() { continuation.finish() }
}
#endif
