import Foundation

/// The huecos each board last reported, by the board's Bluetooth identifier. The board owns
/// its huecos; the phone keeps this copy to show them while the board is away and to set them
/// up again on a new board.
///
/// A new board starts restoring from the board used before it. Pairing a computer clears its
/// hueco on the board, so a hueco is restored once it is paired and still has no name or icon:
/// it gets the name, icon, layout, chat mode, "solo al despertar" and Mando that the same hueco
/// had on the old board. Each hueco is restored once.
final class SlotCache {
    private struct Slot: Codable, Equatable {
        var id: UInt8
        var paired: Bool
        var chat: Bool
        var wakeOnly: Bool
        var mandoOff: Bool? // nil in copies saved before the Mando switch
        var layout: UInt8?
        var icon: String
        var name: String

        var isBlank: Bool { icon.isEmpty && name.isEmpty }
    }

    private struct Restore: Codable, Equatable {
        var from: UUID
        var done: Set<UInt8> = []
    }

    private struct Saved: Codable, Equatable {
        var boards: [UUID: [Slot]] = [:]
        var restoring: [UUID: Restore] = [:]
        var lastBoard: UUID?
    }

    private static let key = StorageKey("VozKeySlotCache", default: Saved())
    private let storage: any SettingsStorage

    init(storage: any SettingsStorage) { self.storage = storage }

    /// The huecos `board` reported last time, all disconnected; empty for a board never seen.
    func slots(of board: UUID) -> [VozKeyProtocol.Target] {
        (storage[Self.key].boards[board] ?? []).map { slot in
            var target = VozKeyProtocol.Target(id: slot.id, connected: false, wakeOnly: slot.wakeOnly,
                                               icon: slot.icon, name: slot.name)
            target.paired = slot.paired
            target.chat = slot.chat
            target.mandoOff = slot.mandoOff ?? false
            target.layout = slot.layout.flatMap(VozKeyProtocol.Layout.init(rawValue:))
            return target
        }
    }

    /// Keeps the whole list `board` reports and returns the writes that restore its blank
    /// paired huecos from the previous board.
    func save(_ targets: [VozKeyProtocol.Target], of board: UUID) -> [Data] {
        var saved = storage[Self.key]
        if saved.boards[board] == nil, let previous = saved.lastBoard, previous != board, saved.boards[previous] != nil {
            saved.restoring[board] = Restore(from: previous)
        }
        let slots = targets.map {
            Slot(id: $0.id, paired: $0.paired, chat: $0.chat, wakeOnly: $0.wakeOnly, mandoOff: $0.mandoOff,
                 layout: $0.layout?.rawValue, icon: $0.icon, name: $0.name)
        }
        saved.boards[board] = slots
        saved.lastBoard = board

        var writes: [Data] = []
        if var restore = saved.restoring[board] {
            let old = Dictionary((saved.boards[restore.from] ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            for slot in slots where slot.paired && slot.isBlank && !restore.done.contains(slot.id) {
                guard let was = old[slot.id], !was.isBlank else { continue }
                writes += Self.writes(restoring: was)
                restore.done.insert(slot.id)
            }
            saved.restoring[board] = restore
        }
        storage[Self.key] = saved
        return writes
    }

    private static func writes(restoring slot: Slot) -> [Data] {
        var writes = [VozKeyProtocol.setName(slot: slot.id, slot.name), VozKeyProtocol.setIcon(slot: slot.id, slot.icon),
                      VozKeyProtocol.setChatMode(slot: slot.id, slot.chat)]
        if let layout = slot.layout.flatMap(VozKeyProtocol.Layout.init(rawValue:)) {
            writes.append(VozKeyProtocol.setLayout(slot: slot.id, layout))
        }
        if slot.id < VozKeyProtocol.slotCount { writes.append(VozKeyProtocol.setWakeOnly(slot: slot.id, slot.wakeOnly)) }
        // A new board starts with the Mando on everywhere.
        if slot.mandoOff == true { writes.append(VozKeyProtocol.setMando(slot: slot.id, false)) }
        return writes
    }
}
