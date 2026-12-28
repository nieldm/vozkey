import Foundation

/// The Placa simulada: stands in for the board inside the phone. It keeps the state the board
/// would notify (active target, slots), answers an app-list request with sample apps, and notes
/// every write with its time.
struct SimulatedBoard {
    /// One write as the board would have received it.
    struct Entry: Identifiable, Equatable, Sendable {
        let id: Int
        let date: Date
        /// TEXT, SET_TARGET, KEY…
        let kind: String
        /// The active target when it arrived: where TEXT, KEY and a KEY_COMBO to 0xFF land.
        let active: UInt8
        /// What it says, decoded: the text, the key, the combo.
        let summary: String
        /// The writes exactly as sent; TEXT may take several chunks.
        let writes: [Data]
    }

    private(set) var active: UInt8 = 0
    private(set) var targets: [VozKeyProtocol.Target] = Self.sampleTargets
    private(set) var log: [Entry] = []

    /// Bytes of one ATT write over the usual iPhone MTU (247 − 3), for splitting TEXT as the link does.
    static let maxWrite = 244

    /// Mac and PC connected, a sleeping laptop that only connects when woken, and USB.
    static let sampleTargets: [VozKeyProtocol.Target] = [
        target(0, connected: true, name: "Mac", icon: "💻"),
        target(1, connected: true, name: "PC", icon: "🎮"),
        target(2, connected: false, wakeOnly: true, name: "Portátil", icon: "🧳"),
        target(VozKeyProtocol.usbTarget, connected: true, name: "", icon: ""),
    ]

    /// The open apps each desktop client reports when asked.
    static let sampleApps: [UInt8: ClientState] = [
        0: ClientState(apps: [
            .init(id: "com.apple.Safari", name: "Safari", active: true, windows: ["Inicio", "GitHub"]),
            .init(id: "com.apple.Terminal", name: "Terminal", active: false, windows: ["vozkey"]),
            .init(id: "com.apple.MobileSMS", name: "Mensajes", active: false, windows: []),
        ]),
        1: ClientState(apps: [
            .init(id: "Discord.exe", name: "Discord", active: true, windows: ["#general"]),
            .init(id: "Wow.exe", name: "World of Warcraft", active: false, windows: ["World of Warcraft"]),
        ]),
    ]

    /// The `status` notification the board would send now.
    var status: VozKeyProtocol.Status {
        let mask = targets.filter { !$0.isUSB && $0.connected }.reduce(UInt8(0)) { $0 | (1 << $1.id) }
        let usb = targets.first(where: \.isUSB)?.connected == true
        return VozKeyProtocol.Status(activeTarget: active, connectedMask: mask, usbConnected: usb)
    }

    /// TEXT as the link sends it: one entry per message, with its chunks.
    mutating func receive(text: String, chatMaxChars: Int?, at date: Date = Date()) throws {
        for part in VozKeyProtocol.textMessages(text, maxChars: chatMaxChars) {
            let chunks = try VozKeyProtocol.textChunks(part, maxWrite: Self.maxWrite)
            let pieces = chunks.count == 1 ? "" : " (\(chunks.count) chunks)"
            note("TEXT", "«\(part)»\(pieces)", chunks, at: date)
        }
    }

    /// Any other write. Returns the app lists the desktop clients would send back, by slot.
    @discardableResult
    mutating func receive(_ data: Data, at date: Date = Date()) -> [UInt8: ClientState] {
        let b = [UInt8](data)
        guard let type = b.first else { return [:] }
        let arg = b.count > 1 ? b[1] : 0
        let rest = Data(b.dropFirst(2))
        switch type {
        case 0x02:
            note("SET_TARGET", "→ \(name(arg))", [data], at: date)
            if arg == VozKeyProtocol.broadcastTarget || targets.contains(where: { $0.id == arg }) {
                active = arg
                wake(arg) // choosing a sleeping slot wakes it
            }
        case 0x07:
            let key = VozKeyProtocol.SpecialKey(rawValue: arg).map { "\($0)" } ?? "0x\(hex(arg))"
            note("KEY", key, [data], at: date)
        case 0x0D:
            let steps = stride(from: 2, to: b.count - 1, by: 2)
                .map { KeyCombo(modifiers: b[$0], key: b[$0 + 1]).symbols }.joined(separator: " → ")
            note("KEY_COMBO", "\(name(arg)): \(steps)", [data], at: date)
        case 0x0E:
            let kind = b.count > 2 ? HostAction.Kind(rawValue: b[2]) : nil
            let argument = String(decoding: b.dropFirst(3), as: UTF8.self)
            let what = (kind.map { "\($0)" } ?? "\(b.count > 2 ? b[2] : 0)") + (argument.isEmpty ? "" : " «\(argument)»")
            note("HOST_ACTION", "\(name(arg)): \(what)", [data], at: date)
            if kind == .refresh { return apps(for: arg) }
        case 0x10:
            let usage = b.count > 3 ? UInt16(b[2]) | UInt16(b[3]) << 8 : 0
            let key = MediaKey.allCases.first { $0.usage == usage }.map { "\($0)" } ?? "0x" + String(usage, radix: 16)
            note("MEDIA", "\(name(arg)): \(key)", [data], at: date)
        case 0x0F:
            note("MANDO", "\(name(arg)): \(hex(rest))", [data], at: date)
        case 0x0B:
            note("WAKE", name(arg), [data], at: date)
            wake(arg)
        default:
            note(Self.names[type] ?? "0x\(hex(type))", "\(name(arg)) \(hex(rest))", [data], at: date)
        }
        return [:]
    }

    mutating func clear() { log = [] }

    /// The whole log as text, one line per write, for sharing.
    var transcript: String {
        log.map { "\(Self.time($0.date))  \($0.kind)  [\(name($0.active))]  \($0.summary)  \($0.writes.map(hex).joined(separator: " | "))" }
            .joined(separator: "\n")
    }

    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second().secondFraction(.fractional(3)))
    }

    /// The log names targets the way the protocol does: "Mac", "slot 4", "USB" or "all".
    /// The Registro screen puts the interface names on top (`SimulatedBoardView`).
    func name(_ id: UInt8) -> String {
        if id == VozKeyProtocol.broadcastTarget { return "all" }
        if id == VozKeyProtocol.usbTarget { return "USB" }
        let name = targets.first { $0.id == id }?.name ?? ""
        return name.isEmpty ? "slot \(id + 1)" : name
    }

    func hex(_ data: Data) -> String { data.map { hex($0) }.joined(separator: " ") }

    private func hex(_ byte: UInt8) -> String { String(format: "%02X", byte) }

    private static let names: [UInt8: String] = [
        0x03: "SET_LAYOUT", 0x04: "SET_CHAT_MODE", 0x05: "PAIR_NEW", 0x06: "FORGET", 0x08: "SET_NAME",
        0x09: "SET_ICON", 0x0A: "SET_WAKE_ONLY", 0x0C: "OPEN_PAIRING",
        0x11: "SET_MANDO",
    ]

    private mutating func note(_ kind: String, _ summary: String, _ writes: [Data], at date: Date) {
        log.append(Entry(id: log.count, date: date, kind: kind, active: active, summary: summary, writes: writes))
    }

    private mutating func wake(_ id: UInt8) {
        guard let i = targets.firstIndex(where: { $0.id == id }) else { return }
        targets[i].connected = true
    }

    /// A slot's client answers for itself; broadcast asks every connected client.
    private func apps(for id: UInt8) -> [UInt8: ClientState] {
        let asked = id == VozKeyProtocol.broadcastTarget ? targets.filter(\.connected).map(\.id) : [id]
        return Self.sampleApps.filter { asked.contains($0.key) }
    }

    private static func target(_ id: UInt8, connected: Bool, wakeOnly: Bool = false, name: String, icon: String)
        -> VozKeyProtocol.Target {
        VozKeyProtocol.Target(id: id, connected: connected, wakeOnly: wakeOnly, icon: icon, name: name)
    }
}
