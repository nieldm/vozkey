import Carbon.HIToolbox
import Foundation

/// The Mac por la red plays the board and its one target at once: it reads the board's `command`
/// writes (docs/protocol.md) and answers with the board's `status` and `targets`. What only a board
/// can do (Mando, waking, pairing huecos, layouts) is ignored; the iPhone says so.
struct NetworkBoard {
    static let target: UInt8 = 0xFD
    static let broadcast: UInt8 = 0xFF

    var name: String
    var icon = "💻"
    var chat = false
    /// Push to talk from this Mac's shortcut, as the board's Kana LED bit.
    var talking = false
    private(set) var active = target
    private var text = Data()
    private var nextChunk: UInt8 = 0

    init(name: String) { self.name = name }

    /// What a write makes the Mac do.
    enum Effect: Equatable {
        case keys([Keystroke])
        case host(HostAction)
        /// An NX key type, as `HostActions.mediaKey` posts it.
        case media(Int32)
        /// The target or the active selection changed: send `status` and `targets` again.
        case changed
    }

    mutating func receive(_ command: Data) -> [Effect] {
        let b = [UInt8](command)
        guard let type = b.first else { return [] }
        let arg = b.count > 1 ? b[1] : 0
        switch type {
        case 0x01: return receiveText(b)
        case 0x02:
            if arg == Self.target || arg == Self.broadcast { active = arg }
            return [.changed] // the iPhone waits for a status that confirms it
        case 0x04 where arg == Self.target && b.count == 3:
            chat = b[2] != 0
            return [.changed]
        case 0x07:
            let keys: [UInt8: Keystroke] = [0x01: .enter, 0x02: .key(CGKeyCode(kVK_Delete), []),
                                            0x03: .key(CGKeyCode(kVK_Escape), [])]
            return keys[arg].map { [.keys([$0])] } ?? []
        case 0x08 where arg == Self.target:
            name = String(decoding: b.dropFirst(2), as: UTF8.self)
            return [.changed]
        case 0x09 where arg == Self.target:
            icon = String(decoding: b.dropFirst(2), as: UTF8.self)
            return [.changed]
        case 0x0D where reaches(arg):
            let steps = stride(from: 2, to: b.count - 1, by: 2).compactMap { i in
                Keystroke.keyCode(hid: b[i + 1]).map { Keystroke.key($0, Keystroke.flags(hid: b[i])) }
            }
            return steps.isEmpty ? [] : [.keys(steps)]
        case 0x0E where reaches(arg):
            return HostAction(Data(b.dropFirst(2))).map { [.host($0)] } ?? []
        case 0x10 where reaches(arg) && b.count == 4:
            return Self.media[UInt16(b[2]) | UInt16(b[3]) << 8].map { [.media($0)] } ?? []
        default:
            return []
        }
    }

    /// This Mac, or the active selection, which is always this Mac here.
    private func reaches(_ target: UInt8) -> Bool { target == Self.target || target == Self.broadcast }

    /// TEXT chunks, put together as the board does: `seq` 0 starts a message, a gap drops it, and
    /// chat mode wraps the whole message in Enter.
    private mutating func receiveText(_ b: [UInt8]) -> [Effect] {
        guard b.count >= 2 else { return [] }
        let index = b[1] & 0x7F, last = b[1] & 0x80 != 0
        if index == 0 { text = Data() } else if index != nextChunk { text = Data(); nextChunk = 0; return [] }
        text.append(contentsOf: b.dropFirst(2))
        nextChunk = index &+ 1
        guard last else { return [] }
        let message = String(decoding: text, as: UTF8.self)
        text = Data()
        nextChunk = 0
        let typed = Keystroke.typing(message)
        return [.keys(chat ? [.enter] + typed + [.enter] : typed)]
    }

    /// MEDIA usages (Consumer page) and the NX key types that play them.
    private static let media: [UInt16: Int32] = [
        0x00CD: 16, 0x00B5: 17, 0x00B6: 18, 0x00E2: 7, 0x00E9: 0, 0x00EA: 1, 0x00B8: 14,
    ]

    /// The board's `status` (8 bytes): version 3, the active selection, no huecos, typing and push to talk.
    func status(typing: Bool = false) -> Data {
        Data([3, active, 0, 0xFF, (typing ? 0x01 : 0) | (talking ? 0x10 : 0), 0, 0, 0])
    }

    /// One `targets` record (28 bytes): paired, connected and chat mode; no layout.
    var targets: Data {
        let flags: UInt8 = 0b011 | (chat ? 0b100 : 0)
        return Data([Self.target, flags, 0xFF]) + Self.padded(icon, 8) + Self.padded(name, 17)
    }

    /// Whole characters that fit in `length` bytes, then zeros.
    static func padded(_ text: String, _ length: Int) -> Data {
        var cut = Substring(text)
        while cut.utf8.count > length { cut = cut.dropLast() }
        return Data(cut.utf8) + Data(repeating: 0, count: length - cut.utf8.count)
    }
}
