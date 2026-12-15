import CoreBluetooth
import Foundation

/// Wire format from docs/protocol.md. The only place the app knows byte layouts.
enum VozKeyProtocol {
    static let service = CBUUID(string: "59955853-3d47-4faa-be9a-2a65ec739a65")
    static let command = CBUUID(string: "a2ec7296-fa78-4d1e-b0b2-e9dc195b54c2")

    enum SpecialKey: UInt8 {
        case enter = 0x01, backspace = 0x02, escape = 0x03
    }

    static let maxChunks = 128
    static let lastFlag: UInt8 = 0x80

    enum ChunkError: Error, Equatable {
        case empty
        case tooLong(chunks: Int)
        case payloadTooSmall
    }

    /// Splits text into TEXT writes: [0x01, seq | last, utf8...]. `maxWrite` is the
    /// ATT write length the link allows (MTU - 3), so each chunk carries maxWrite - 2
    /// bytes of text, i.e. MTU - 5. Characters are never split across chunks.
    static func textChunks(_ text: String, maxWrite: Int) throws -> [Data] {
        let maxPayload = maxWrite - 2
        guard maxPayload >= 4 else { throw ChunkError.payloadTooSmall }
        guard !text.isEmpty else { throw ChunkError.empty }

        var payloads: [Data] = []
        var current = Data()
        for character in text {
            let bytes = Data(String(character).utf8)
            // A grapheme wider than a whole chunk (long emoji sequence) falls back to scalars.
            let pieces = bytes.count <= maxPayload
                ? [bytes]
                : String(character).unicodeScalars.map { Data(String($0).utf8) }
            for piece in pieces {
                if current.count + piece.count > maxPayload {
                    payloads.append(current)
                    current = Data()
                }
                current.append(piece)
            }
        }
        payloads.append(current)

        guard payloads.count <= maxChunks else { throw ChunkError.tooLong(chunks: payloads.count) }
        return payloads.enumerated().map { index, payload in
            let last = index == payloads.count - 1
            return Data([0x01, UInt8(index) | (last ? lastFlag : 0)]) + payload
        }
    }

    static func key(_ key: SpecialKey) -> Data {
        Data([0x07, key.rawValue])
    }
}
