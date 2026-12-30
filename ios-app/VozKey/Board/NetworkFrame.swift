import Foundation

// The Mac app compiles this file too (desktop/mac/project.yml): both ends share one wire format.

/// One message between the iPhone and the Mac por la red over TCP (docs/protocol.md): a kind,
/// the payload's length (4 bytes, little-endian) and the payload, which carries the same bytes
/// as the board's characteristic of that kind.
nonisolated struct NetworkFrame: Equatable, Sendable {
    enum Kind: UInt8, Sendable {
        /// iPhone → Mac: one `command` write.
        case command = 0x01
        /// Mac → iPhone: the value of a `status`, `targets`, `focus` or `data` notification.
        case status = 0x02, targets = 0x03, focus = 0x04, data = 0x05
        /// Pairing only, both ways: the sender's X25519 public key (32) and its name, UTF-8.
        case pair = 0x10
    }

    var kind: Kind
    var payload: Data

    static let headerLength = 5
    /// A longer payload means a broken or hostile peer: the reader stops.
    static let maxPayload = 1 << 20

    var encoded: Data {
        let n = UInt32(payload.count)
        return Data([kind.rawValue, UInt8(n & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n >> 16 & 0xFF), UInt8(n >> 24)])
            + payload
    }
}

/// Cuts a TCP byte stream into frames, however the bytes arrive. Skips kinds it does not know.
nonisolated struct FrameReader: Sendable {
    enum Failure: Error, Equatable {
        case tooLong(Int)
    }

    private var buffer = Data()

    mutating func feed(_ bytes: Data) throws -> [NetworkFrame] {
        buffer.append(bytes)
        var frames: [NetworkFrame] = []
        while buffer.count >= NetworkFrame.headerLength {
            let b = buffer.startIndex
            let length = (0..<4).reduce(0) { $0 | Int(buffer[b + 1 + $1]) << (8 * $1) }
            guard length <= NetworkFrame.maxPayload else { throw Failure.tooLong(length) }
            let end = b + NetworkFrame.headerLength + length
            guard buffer.endIndex >= end else { break }
            if let kind = NetworkFrame.Kind(rawValue: buffer[b]) {
                frames.append(NetworkFrame(kind: kind, payload: Data(buffer[(b + NetworkFrame.headerLength)..<end])))
            }
            buffer = Data(buffer[end...])
        }
        return frames
    }
}
