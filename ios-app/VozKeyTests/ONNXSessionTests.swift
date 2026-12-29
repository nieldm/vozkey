import Foundation
import Testing
@testable import VozKey

/// ONNX Runtime runs a model from a file: named tensors in, named tensors out, its messages as errors.
struct ONNXSessionTests {
    private final class Anchor {}

    /// sum = x + y, doubled = ids + ids (scripts/onnxruntime/make-tiny-model.py).
    static let tiny = Bundle(for: Anchor.self).url(forResource: "tiny", withExtension: "onnx")!

    /// The Spanish Kitten model in the Mac's cache (scripts/build-onnxruntime.sh downloads it). The
    /// simulator gives its processes the Mac's home in SIMULATOR_HOST_HOME; on a phone there is none.
    nonisolated static let kitten = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"]
        .map { URL(filePath: $0).appending(path: "Library/Caches/vozkey/kitten-model/kitten_tts_2_nano_es.onnx") }
        .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }

    @Test func itRunsTheModelOnNamedTensors() throws {
        let session = try ONNXSession(model: Self.tiny)
        let out = try session.run([
            "x": .float(shape: [3], values: [1, 2, 3]),
            "y": .float(shape: [3], values: [0.5, 0.5, 0.5]),
            "ids": .int64(shape: [1, 4], values: [1, 2, -3, 40]),
        ], outputs: ["sum", "doubled"])
        #expect(out["sum"] == .float(shape: [3], values: [1.5, 2.5, 3.5]))
        #expect(out["doubled"] == .int64(shape: [1, 4], values: [2, 4, -6, 80]))
    }

    @Test func aFailedCallThrowsTheRuntimesMessage() throws {
        let session = try ONNXSession(model: Self.tiny)
        let error = #expect(throws: ONNXError.self) {
            try session.run(["x": .float(shape: [3], values: [1, 2, 3])], outputs: ["nada"])
        }
        #expect(error?.description.contains("nada") == true)
        #expect(throws: ONNXError.self) { try ONNXSession(model: URL(filePath: "/no/existe.onnx")) }
    }

    @Test func aShapeThatDoesNotFitItsValuesIsAnError() throws {
        let session = try ONNXSession(model: Self.tiny)
        #expect(throws: ONNXError.self) {
            try session.run(["x": .float(shape: [4], values: [1, 2, 3])], outputs: ["sum"])
        }
    }

    @Test(.enabled(if: kitten != nil, "Sin el modelo de Kitten en ~/Library/Caches/vozkey/kitten-model"))
    func theSpanishKittenModelSpeaks() throws {
        let session = try ONNXSession(model: try #require(Self.kitten))
        let ids: [Int64] = [0, 43, 47, 56, 0]
        let out = try session.run([
            "input_ids": .int64(shape: [1, ids.count], values: ids),
            "style": .float(shape: [1, 256], values: Array(repeating: 0, count: 256)),
            "speed": .float(shape: [1], values: [1]),
        ], outputs: ["waveform", "durations"])
        guard case let .float(_, waveform) = out["waveform"], case let .int64(shape, durations) = out["durations"] else {
            Issue.record("Salidas inesperadas: \(out)")
            return
        }
        #expect(!waveform.isEmpty)
        #expect(shape == [ids.count] && durations.count == ids.count)
    }
}
