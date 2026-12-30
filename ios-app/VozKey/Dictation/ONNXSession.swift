import Foundation
import onnxruntime

/// A tensor that goes into or comes out of an `ONNXSession`: its shape and its elements, in row-major order.
/// Only the element types Kitten uses.
nonisolated enum ONNXTensor: Equatable, Sendable {
    case float(shape: [Int], values: [Float])
    case int64(shape: [Int], values: [Int64])
}

/// ONNX Runtime's message for a call that failed.
nonisolated struct ONNXError: Error, Equatable, CustomStringConvertible {
    let description: String
}

/// A model loaded in ONNX Runtime (the reduced build of `scripts/build-onnxruntime.sh`, on the CPU).
/// Everything it holds in the runtime is released when it is.
nonisolated final class ONNXSession {
    private let api: UnsafePointer<OrtApi>
    private let env: OpaquePointer
    private let session: OpaquePointer

    init(model: URL) throws(ONNXError) {
        guard let api = OrtGetApiBase().pointee.GetApi(UInt32(ORT_API_VERSION)) else {
            throw ONNXError(description: "ONNX Runtime no ofrece la API \(ORT_API_VERSION)")
        }
        self.api = api
        var env: OpaquePointer?
        try Self.check(api, api.pointee.CreateEnv(ORT_LOGGING_LEVEL_WARNING, "VozKey", &env))
        guard let env else { throw ONNXError(description: "ONNX Runtime no creó el entorno") }
        do throws(ONNXError) {
            var options: OpaquePointer?
            try Self.check(api, api.pointee.CreateSessionOptions(&options))
            defer { api.pointee.ReleaseSessionOptions(options) }
            // Without the arena each run gives its memory back: with it the iPhone kept Kitten's peak (some 300 MB).
            try Self.check(api, api.pointee.DisableCpuMemArena(options))
            // No QDQ graph rewrites, so the int8 weights are dequantized on load: on the iPhone Kitten synthesizes
            // about a quarter faster (RTF 0.076 → 0.058), and a token may round to one frame off kittenml.
            try Self.check(api, api.pointee.AddSessionConfigEntry(options, "session.disable_quant_qdq", "1"))
            var session: OpaquePointer?
            try Self.check(api, model.path.withCString { api.pointee.CreateSession(env, $0, options, &session) })
            guard let session else { throw ONNXError(description: "ONNX Runtime no creó la sesión") }
            self.env = env
            self.session = session
        } catch {
            api.pointee.ReleaseEnv(env)
            throw error
        }
    }

    deinit {
        api.pointee.ReleaseSession(session)
        api.pointee.ReleaseEnv(env)
    }

    /// Runs the model on `inputs`, by input name, and returns the `outputs` named.
    func run(_ inputs: [String: ONNXTensor], outputs: [String]) throws(ONNXError) -> [String: ONNXTensor] {
        let feeds = Array(inputs)
        var inputValues: [OpaquePointer?] = []
        var outputValues = [OpaquePointer?](repeating: nil, count: outputs.count)
        defer { (inputValues + outputValues).forEach { api.pointee.ReleaseValue($0) } }
        for (_, tensor) in feeds { inputValues.append(try value(tensor)) }

        let inputNames = feeds.map { strdup($0.key) }
        let outputNames = outputs.map { strdup($0) }
        defer { (inputNames + outputNames).forEach { free($0) } }
        try check(api.pointee.Run(session, nil, inputNames.map { UnsafePointer($0) }, inputValues,
                                  feeds.count, outputNames.map { UnsafePointer($0) }, outputs.count, &outputValues))

        var result: [String: ONNXTensor] = [:]
        for (name, value) in zip(outputs, outputValues) { result[name] = try tensor(value) }
        return result
    }

    /// An ONNX Runtime value with a copy of `tensor`.
    private func value(_ tensor: ONNXTensor) throws(ONNXError) -> OpaquePointer? {
        switch tensor {
        case let .float(shape, values): try value(shape, values, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT)
        case let .int64(shape, values): try value(shape, values, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64)
        }
    }

    private func value<Element>(_ shape: [Int], _ values: [Element], _ type: ONNXTensorElementDataType) throws(ONNXError) -> OpaquePointer? {
        guard shape.reduce(1, *) == values.count else {
            throw ONNXError(description: "La forma \(shape) no cuadra con \(values.count) elementos")
        }
        var allocator: UnsafeMutablePointer<OrtAllocator>?
        try check(api.pointee.GetAllocatorWithDefaultOptions(&allocator))
        let dims = shape.map(Int64.init)
        var value: OpaquePointer?
        try check(api.pointee.CreateTensorAsOrtValue(allocator, dims, dims.count, type, &value))
        var data: UnsafeMutableRawPointer?
        do throws(ONNXError) {
            try check(api.pointee.GetTensorMutableData(value, &data))
        } catch {
            api.pointee.ReleaseValue(value)
            throw error
        }
        values.withUnsafeBytes { bytes in
            if let source = bytes.baseAddress { data?.copyMemory(from: source, byteCount: bytes.count) }
        }
        return value
    }

    /// A copy of an output value.
    private func tensor(_ value: OpaquePointer?) throws(ONNXError) -> ONNXTensor {
        var info: OpaquePointer?
        try check(api.pointee.GetTensorTypeAndShape(value, &info))
        defer { api.pointee.ReleaseTensorTypeAndShapeInfo(info) }
        var type = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED
        var rank = 0
        var count = 0
        try check(api.pointee.GetTensorElementType(info, &type))
        try check(api.pointee.GetDimensionsCount(info, &rank))
        var dims = [Int64](repeating: 0, count: rank)
        try check(api.pointee.GetDimensions(info, &dims, rank))
        try check(api.pointee.GetTensorShapeElementCount(info, &count))
        var data: UnsafeMutableRawPointer?
        try check(api.pointee.GetTensorMutableData(value, &data))
        let shape = dims.map(Int.init)
        switch type {
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT:
            return .float(shape: shape, values: Array(UnsafeBufferPointer(start: data?.assumingMemoryBound(to: Float.self), count: count)))
        case ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64:
            return .int64(shape: shape, values: Array(UnsafeBufferPointer(start: data?.assumingMemoryBound(to: Int64.self), count: count)))
        default:
            throw ONNXError(description: "Una salida es de un tipo que VozKey no lee (\(type.rawValue))")
        }
    }

    private func check(_ status: OpaquePointer?) throws(ONNXError) { try Self.check(api, status) }

    private static func check(_ api: UnsafePointer<OrtApi>, _ status: OpaquePointer?) throws(ONNXError) {
        guard let status else { return }
        defer { api.pointee.ReleaseStatus(status) }
        throw ONNXError(description: api.pointee.GetErrorMessage(status).map { String(cString: $0) } ?? "ONNX Runtime falló sin mensaje")
    }
}
