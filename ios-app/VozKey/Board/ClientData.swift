import Foundation

/// What a desktop client reports about its machine (open apps and their windows), sent as
/// JSON in DATA chunks and relayed by the board (docs/protocol.md).
struct ClientState: Codable, Equatable, Sendable {
    struct App: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var name: String
        var active: Bool
        var windows: [String]
    }

    var apps: [App]
}

/// Joins the `data` chunks of each target: [slot, seq, payload]. `seq` bits 0-6 are the chunk
/// index, bit 7 marks the last chunk. Index 0 starts a new message; a gap drops it.
struct DataAssembler {
    private var partial: [UInt8: (next: UInt8, data: Data)] = [:]
    /// The slot whose message the latest chunk dropped, out of order; nil otherwise.
    private(set) var dropped: UInt8?

    mutating func feed(_ value: Data) -> (slot: UInt8, message: Data)? {
        let b = [UInt8](value)
        guard b.count >= 2 else { return nil }
        let slot = b[0], index = b[1] & 0x7F, last = b[1] & 0x80 != 0
        let payload = Data(b.dropFirst(2))
        dropped = nil
        if index == 0 {
            partial[slot] = (1, payload)
        } else if let p = partial[slot], p.next == index {
            partial[slot] = (index + 1, p.data + payload)
        } else {
            if partial.removeValue(forKey: slot) != nil { dropped = slot }
            return nil
        }
        guard last, let done = partial.removeValue(forKey: slot) else { return nil }
        return (slot, done.data)
    }
}
