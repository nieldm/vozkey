import Foundation

/// The four Spanish voices of Kitten TTS 2 Nano. Raw values are their keys in `voices_es.npz` and in the settings.
nonisolated enum KittenVoice: String, CaseIterable, Identifiable, Codable, Sendable {
    case sofia, elena, pablo, mateo

    var id: Self { self }
    /// As the model card names them.
    var name: String { rawValue.capitalized }

    /// The two of each gender: Sofia and Elena, Pablo and Mateo.
    init(_ voice: PluginVoice) {
        let voices: [Self] = voice.gender == .female ? [.sofia, .elena] : [.pablo, .mateo]
        self = voices[voice.variant % voices.count]
    }
}

/// What went wrong with Kitten's files or a synthesis, in plain words.
nonisolated struct KittenError: Error, Equatable, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// The style vectors of each voice in `voices_es.npz`: one row of 256 floats per input length, 510 rows.
/// The file is a zip of `.npy` arrays, stored without compression (as numpy's `savez` writes it).
nonisolated struct KittenVoicePack: Sendable {
    static let rows = 510
    static let width = 256
    private let voices: [String: [Float]]

    init(contentsOf url: URL) throws {
        try self.init(npz: Data(contentsOf: url))
    }

    init(npz: Data) throws(KittenError) {
        var voices: [String: [Float]] = [:]
        for (name, npy) in try Self.entries(npz) where name.hasSuffix(".npy") {
            voices[String(name.dropLast(4))] = try Self.matrix(npy, name: name)
        }
        guard !voices.isEmpty else { throw KittenError(message: "El paquete de voces está vacío") }
        self.voices = voices
    }

    /// The voices the pack holds, by key.
    var keys: Set<String> { Set(voices.keys) }

    /// The style row for an input of `row` + 1 tokens; longer inputs take the last row.
    func style(_ voice: KittenVoice, row: Int) throws(KittenError) -> [Float] {
        guard let matrix = voices[voice.rawValue] else { throw KittenError(message: "El paquete no tiene la voz \(voice.name)") }
        let start = min(max(row, 0), Self.rows - 1) * Self.width
        return Array(matrix[start..<start + Self.width])
    }

    /// The files of a zip, by name, from its local headers. Only stored files: anything else is an error.
    private static func entries(_ zip: Data) throws(KittenError) -> [(String, Data)] {
        let bytes = [UInt8](zip)
        func uint(_ at: Int, _ count: Int) -> UInt64 {
            (0..<count).reduce(0) { $0 | UInt64(bytes[at + $1]) << (8 * $1) }
        }
        var out: [(String, Data)] = []
        var at = 0
        while at + 30 <= bytes.count, uint(at, 4) == 0x0403_4B50 {
            let method = uint(at + 8, 2)
            var size = uint(at + 18, 4)
            let nameLength = Int(uint(at + 26, 2))
            let extraLength = Int(uint(at + 28, 2))
            guard at + 30 + nameLength + extraLength <= bytes.count else { break }
            let name = String(decoding: bytes[at + 30..<at + 30 + nameLength], as: UTF8.self)
            if size == 0xFFFF_FFFF { size = zip64Size(bytes, extra: at + 30 + nameLength, length: extraLength, read: uint) ?? size }
            guard method == 0 else { throw KittenError(message: "\(name) está comprimido; el paquete de voces debe ir sin comprimir") }
            let start = at + 30 + nameLength + extraLength
            guard start + Int(size) <= bytes.count else { throw KittenError(message: "\(name) está cortado") }
            out.append((name, Data(bytes[start..<start + Int(size)])))
            at = start + Int(size)
        }
        return out
    }

    /// The compressed size in a ZIP64 extra field (id 1: original size, then compressed size).
    private static func zip64Size(_ bytes: [UInt8], extra: Int, length: Int, read: (Int, Int) -> UInt64) -> UInt64? {
        var at = extra
        while at + 4 <= extra + length {
            let id = read(at, 2)
            let size = Int(read(at + 2, 2))
            if id == 1, size >= 16 { return read(at + 12, 8) }
            at += 4 + size
        }
        return nil
    }

    /// A little-endian float32 [510, 256] `.npy` array, in C order.
    private static func matrix(_ npy: Data, name: String) throws(KittenError) -> [Float] {
        let bytes = [UInt8](npy)
        guard bytes.count > 10, bytes[0] == 0x93, bytes[1...5].elementsEqual("NUMPY".utf8) else {
            throw KittenError(message: "\(name) no es un array de numpy")
        }
        // Version 1 gives the header's length in 2 bytes, later versions in 4.
        let prefix = bytes[6] == 1 ? 10 : 12
        let headerLength = (8..<prefix).reduce(0) { $0 | Int(bytes[$1]) << (8 * ($1 - 8)) }
        let dataStart = prefix + headerLength
        guard dataStart <= bytes.count else { throw KittenError(message: "\(name) está cortado") }
        let header = String(decoding: bytes[prefix..<dataStart], as: UTF8.self)
        let expected = "(\(rows), \(width))"
        guard header.contains("'descr': '<f4'"), header.contains("'fortran_order': False"), header.contains("'shape': \(expected)") else {
            throw KittenError(message: "\(name) no es float32 \(expected): \(header.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        let count = rows * width
        guard bytes.count - dataStart == count * 4 else { throw KittenError(message: "\(name) está cortado") }
        return bytes[dataStart...].withUnsafeBytes { raw in
            (0..<count).map { Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) }
        }
    }
}
