import Foundation

/// A button of the Mando, the gamepad a target sees through the board (docs/protocol.md, MANDO).
/// The four cross arms become the report's hat; the rest are its numbered buttons.
enum MandoButton: String, Codable, CaseIterable, Hashable, Sendable {
    case a, b, x, y, lb, rb, lt, rt, back, start, leftStick, rightStick, guide
    case up, down, left, right

    var name: String {
        switch self {
        case .a: "A"
        case .b: "B"
        case .x: "X"
        case .y: "Y"
        case .lb: "LB"
        case .rb: "RB"
        case .lt: "LT"
        case .rt: "RT"
        case .back: "Back"
        case .start: "Start"
        case .leftStick: String(localized: "Clic stick izquierdo")
        case .rightStick: String(localized: "Clic stick derecho")
        case .guide: "Guide"
        case .up: String(localized: "Cruceta arriba")
        case .down: String(localized: "Cruceta abajo")
        case .left: String(localized: "Cruceta izquierda")
        case .right: String(localized: "Cruceta derecha")
        }
    }

    /// Bit in the report's 16 button bits; nil for a cross arm.
    var bit: Int? {
        switch self {
        case .a: 0
        case .b: 1
        case .x: 2
        case .y: 3
        case .lb: 4
        case .rb: 5
        case .lt: 6
        case .rt: 7
        case .back: 8
        case .start: 9
        case .leftStick: 10
        case .rightStick: 11
        case .guide: 12
        case .up, .down, .left, .right: nil
        }
    }
}

/// Everything the Mando reports at once. Sticks go from -1 to 1 (y grows downward),
/// triggers from 0 (released) to 1.
struct MandoState: Hashable, Sendable {
    struct Stick: Hashable, Sendable {
        var x: Double = 0
        var y: Double = 0
    }

    var held: Set<MandoButton> = []
    var left = Stick()
    var right = Stick()
    var leftTrigger: Double = 0
    var rightTrigger: Double = 0

    var isNeutral: Bool { self == MandoState() }
}

extension VozKeyProtocol {
    static let mandoHatCentered: UInt8 = 8
    static let mandoAxisCenter: UInt8 = 0x80

    /// MANDO with only buttons: sticks centred and triggers released.
    static func mando(slot: UInt8, held: Set<MandoButton>) -> Data {
        mando(slot: slot, state: MandoState(held: held))
    }

    /// MANDO: the whole Mando state for one slot.
    static func mando(slot: UInt8, state: MandoState) -> Data {
        let buttons = state.held.compactMap(\.bit).reduce(UInt16(0)) { $0 | 1 << $1 }
        return Data([0x0F, slot, UInt8(buttons & 0xFF), UInt8(buttons >> 8), hat(state.held),
                     axis(state.left.x), axis(state.left.y), trigger(state.leftTrigger),
                     trigger(state.rightTrigger), axis(state.right.x), axis(state.right.y)])
    }

    private static func axis(_ v: Double) -> UInt8 {
        UInt8(clamping: Int(((min(max(v, -1), 1) + 1) * 127.5 + 0.5).rounded(.down)))
    }

    private static func trigger(_ v: Double) -> UInt8 {
        UInt8(clamping: Int((min(max(v, 0), 1) * 255 + 0.5).rounded(.down)))
    }

    /// 0 up, then clockwise in 45° steps to 7; opposite arms cancel.
    private static func hat(_ held: Set<MandoButton>) -> UInt8 {
        let dy = (held.contains(.down) ? 1 : 0) - (held.contains(.up) ? 1 : 0)
        let dx = (held.contains(.right) ? 1 : 0) - (held.contains(.left) ? 1 : 0)
        switch (dx, dy) {
        case (0, -1): return 0
        case (1, -1): return 1
        case (1, 0): return 2
        case (1, 1): return 3
        case (0, 1): return 4
        case (-1, 1): return 5
        case (-1, 0): return 6
        case (-1, -1): return 7
        default: return mandoHatCentered
        }
    }
}
