import CoreBluetooth
import Foundation

/// Wire format from docs/protocol.md. The only place the app knows byte layouts.
enum VozKeyProtocol {
    static let service = CBUUID(string: "59955853-3d47-4faa-be9a-2a65ec739a65")
    static let command = CBUUID(string: "a2ec7296-fa78-4d1e-b0b2-e9dc195b54c2")
    static let status = CBUUID(string: "445de425-e025-4476-811a-4d4d3c65c04c")
    static let targets = CBUUID(string: "7c12b60e-01bf-45d0-965f-1eabf6947bc7")
    /// [slot, app name UTF-8]: the app in focus on a target, from its desktop client.
    static let focus = CBUUID(string: "9a1d47c2-6e3b-4f08-a5d6-2b8c0e71f4a9")
    /// [slot, seq, JSON chunk]: open apps and windows from a desktop client.
    static let data = CBUUID(string: "5b7d2e91-0c46-4f3a-9d82-71e4a6c3b0f8")

    static func parseFocus(_ data: Data) -> (slot: UInt8, app: String)? {
        guard let slot = data.first else { return nil }
        return (slot, String(decoding: data.dropFirst(), as: UTF8.self))
    }

    static let usbTarget: UInt8 = 0xFE
    /// The Mac por la red: never a board's target, only the Mac app's own over the network.
    static let networkMacTarget: UInt8 = 0xFD

    /// One computer: a Bluetooth slot 0-7, USB or the Mac por la red, not the broadcast selection.
    static func isSingleTarget(_ id: UInt8) -> Bool { id < slotCount || id == usbTarget || id == networkMacTarget }
    static let broadcastTarget: UInt8 = 0xFF
    static let slotCount: UInt8 = 8
    /// Bluetooth slots the board keeps connected at once; choosing a sleeping one puts the
    /// least recently used to sleep.
    static let liveSlots = 4
    /// The most key steps one KEY_COMBO carries.
    static let maxSteps = 8

    enum Layout: UInt8, CaseIterable, Sendable {
        case us = 0, es = 1, usMac = 2
    }

    enum ParseError: Error, Equatable {
        case wrongLength(Int)
    }

    struct Status: Equatable, Sendable {
        var version: UInt8
        var activeTarget: UInt8
        /// Bluetooth slots 0-7; USB is `usbConnected`.
        var connectedMask: UInt8
        var usbConnected: Bool
        var battery: UInt8?
        var typing: Bool
        var pairingOpen: Bool
        var physicalKeyboard: Bool
        var droppedChars: UInt8
        var droppedChunks: UInt8
        var asleep: Bool
        /// Seconds of pairing left as the board last reported (0 when closed).
        var pairingSecondsLeft: UInt8

        static let length = 8

        /// The state a board would report, built in place (the Placa simulada).
        init(activeTarget: UInt8, connectedMask: UInt8, usbConnected: Bool) {
            version = 3
            self.activeTarget = activeTarget
            self.connectedMask = connectedMask
            self.usbConnected = usbConnected
            battery = nil
            typing = false
            pairingOpen = false
            physicalKeyboard = false
            droppedChars = 0
            droppedChunks = 0
            asleep = false
            pairingSecondsLeft = 0
        }

        init(_ data: Data) throws {
            let b = [UInt8](data)
            guard b.count == Self.length else { throw ParseError.wrongLength(b.count) }
            version = b[0]
            activeTarget = b[1]
            connectedMask = b[2]
            battery = b[3] == 0xFF ? nil : b[3]
            typing = b[4] & 0x01 != 0
            pairingOpen = b[4] & 0x02 != 0
            physicalKeyboard = b[4] & 0x04 != 0
            droppedChars = b[5]
            droppedChunks = b[6]
            asleep = b[4] & 0x08 != 0
            usbConnected = b[4] & 0x20 != 0
            pairingSecondsLeft = b[7]
        }
    }

    struct Target: Equatable, Identifiable, Sendable {
        var id: UInt8
        var paired: Bool
        var connected: Bool
        var chat: Bool
        var wakeOnly: Bool
        /// The computer reads a report map without the Mando: it sees only the keyboard.
        var mandoOff = false
        var layout: Layout?
        var icon: String
        var name: String

        static let recordLength = 28
        static let iconLength = 8
        static let nameLength = 17
        /// Bluetooth slots, then USB.
        static let count = Int(VozKeyProtocol.slotCount) + 1

        var isUSB: Bool { id == VozKeyProtocol.usbTarget }
        var isNetworkMac: Bool { id == VozKeyProtocol.networkMacTarget }

        /// A paired slot built in place (the Placa simulada).
        init(id: UInt8, connected: Bool, wakeOnly: Bool = false, icon: String, name: String) {
            self.id = id
            paired = true
            self.connected = connected
            chat = false
            self.wakeOnly = wakeOnly
            layout = nil
            self.icon = icon
            self.name = name
        }

        init(_ data: Data) throws {
            let b = [UInt8](data)
            guard b.count == Self.recordLength else { throw ParseError.wrongLength(b.count) }
            id = b[0]
            paired = b[1] & 0x01 != 0
            connected = b[1] & 0x02 != 0
            chat = b[1] & 0x04 != 0
            wakeOnly = b[1] & 0x08 != 0
            mandoOff = b[1] & 0x10 != 0
            layout = Layout(rawValue: b[2])
            icon = Self.text(b[3..<11])
            name = Self.text(b[11..<28])
        }

        /// Zero padding trimmed; invalid UTF-8 becomes U+FFFD instead of failing.
        private static func text(_ bytes: ArraySlice<UInt8>) -> String {
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }

        /// Parses whole records: a read gives all of them (slots 0-7, then USB), a notification
        /// as many as fit the MTU.
        static func list(_ data: Data) throws -> [Target] {
            let b = [UInt8](data)
            let n = b.count / recordLength
            guard b.count % recordLength == 0, (1...count).contains(n) else { throw ParseError.wrongLength(b.count) }
            return try (0..<n).map { i in
                try Target(Data(b[(i * recordLength)..<((i + 1) * recordLength)]))
            }
        }

        /// `new` records replace the ones with their id; slots stay in id order, USB last.
        static func merge(_ new: [Target], into old: [Target]) -> [Target] {
            var byID = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            for t in new { byID[t.id] = t }
            return byID.values.sorted { $0.id < $1.id }
        }
    }

    static func setTarget(_ target: UInt8) -> Data { Data([0x02, target]) }
    static func setLayout(slot: UInt8, _ layout: Layout) -> Data { Data([0x03, slot, layout.rawValue]) }
    static func setChatMode(slot: UInt8, _ on: Bool) -> Data { Data([0x04, slot, on ? 1 : 0]) }
    static func pairNew(slot: UInt8) -> Data { Data([0x05, slot]) }
    static func forget(slot: UInt8) -> Data { Data([0x06, slot]) }
    static func setWakeOnly(slot: UInt8, _ on: Bool) -> Data { Data([0x0A, slot, on ? 1 : 0]) }
    static func wake(slot: UInt8) -> Data { Data([0x0B, slot]) }
    static func setMando(slot: UInt8, _ on: Bool) -> Data { Data([0x11, slot, on ? 1 : 0]) }
    static func openPairing() -> Data { Data([0x0C]) }
    /// `target`: a slot 0-7 (only that slot, never woken) or `broadcastTarget` (the active selection).
    static func keyCombo(target: UInt8, _ steps: [KeyCombo]) -> Data {
        Data([0x0D, target] + steps.prefix(maxSteps).flatMap { [$0.modifiers, $0.key] })
    }
    /// HOST_ACTION: the board forwards [kind, argument] to the desktop client of `target`
    /// (a slot, or `broadcastTarget` for each client in the active selection).
    static func hostAction(target: UInt8, _ action: HostAction) -> Data {
        Data([0x0E, target, action.kind.rawValue]) + truncatedUTF8(action.argument, maxBytes: HostAction.maxArgumentBytes)
    }
    static func setName(slot: UInt8, _ name: String) -> Data {
        Data([0x08, slot]) + truncatedUTF8(name, maxBytes: Target.nameLength)
    }
    static func setIcon(slot: UInt8, _ icon: String) -> Data {
        Data([0x09, slot]) + truncatedUTF8(icon, maxBytes: Target.iconLength)
    }

    /// Whole grapheme clusters that fit in `maxBytes`. If not even the first cluster fits
    /// (a long ZWJ emoji), keeps its leading scalars, never ending on a joiner or selector.
    static func truncatedUTF8(_ text: String, maxBytes: Int) -> Data {
        var out = Data()
        for character in text {
            let bytes = Data(String(character).utf8)
            guard out.count + bytes.count <= maxBytes else {
                if out.isEmpty {
                    var scalars: [Unicode.Scalar] = []
                    var size = 0
                    for scalar in character.unicodeScalars {
                        let n = String(scalar).utf8.count
                        if size + n > maxBytes { break }
                        scalars.append(scalar)
                        size += n
                    }
                    while let last = scalars.last,
                          last.value == 0x200D || (0xFE00...0xFE0F).contains(last.value) {
                        scalars.removeLast()
                    }
                    out = Data(String(String.UnicodeScalarView(scalars)).utf8)
                }
                break
            }
            out.append(bytes)
        }
        return out
    }

    enum SpecialKey: UInt8, Codable, Sendable {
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

    /// The board reassembles at most 1024 bytes per TEXT message (TEXT_RX_MAX).
    static let maxMessageBytes = 1024

    /// Longest chat line in WoW; chat-mode targets get one message per line.
    static let chatMaxChars = 255

    /// Splits text into messages that fit the board's buffer (and `maxChars`, for
    /// chat lines), at the last space when there is one, never inside a character.
    static func textMessages(_ text: String, maxBytes: Int = maxMessageBytes, maxChars: Int? = nil) -> [String] {
        let limit = maxChars ?? .max
        var out: [String] = []
        var rest = Substring(text)
        while rest.utf8.count > maxBytes || rest.count > limit {
            var end = rest.startIndex
            var bytes = 0
            var chars = 0
            for i in rest.indices {
                let n = String(rest[i]).utf8.count
                if bytes + n > maxBytes || chars == limit { break }
                bytes += n
                chars += 1
                end = rest.index(after: i)
            }
            if end == rest.startIndex { end = rest.index(after: end) }
            if let space = rest[..<end].lastIndex(where: \.isWhitespace), space > rest.startIndex {
                end = rest.index(after: space)
            }
            out.append(String(rest[..<end]))
            rest = rest[end...]
        }
        if !rest.isEmpty { out.append(String(rest)) }
        return out
    }

    static func key(_ key: SpecialKey) -> Data {
        Data([0x07, key.rawValue])
    }
}
