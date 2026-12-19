import Foundation

/// Every Mando input in turn, so a computer's gamepad tester can show that each one arrives:
/// the 13 buttons, the cross in its 8 directions, both sticks round their rim, then both triggers.
enum MandoSweep {
    struct Step: Hashable, Sendable {
        var state: MandoState
        var hold: Duration
    }

    static let buttons: [MandoButton] = MandoButton.allCases.filter { $0.bit != nil }
    static let crossDirections: [Set<MandoButton>] = [
        [.up], [.up, .right], [.right], [.right, .down], [.down], [.down, .left], [.left], [.left, .up],
    ]

    static var steps: [Step] {
        var steps: [Step] = []
        for button in buttons {
            steps.append(Step(state: MandoState(held: [button]), hold: .milliseconds(500)))
            steps.append(Step(state: MandoState(), hold: .milliseconds(150)))
        }
        for arms in crossDirections {
            steps.append(Step(state: MandoState(held: arms), hold: .milliseconds(400)))
        }
        steps.append(Step(state: MandoState(), hold: .milliseconds(150)))
        steps += circle { $0.left = $1 }
        steps += circle { $0.right = $1 }
        steps += ramp { $0.leftTrigger = $1 }
        steps += ramp { $0.rightTrigger = $1 }
        return steps
    }

    /// Two turns of the rim, starting up and going clockwise (y grows downward).
    private static func circle(_ set: (inout MandoState, MandoState.Stick) -> Void) -> [Step] {
        let points = 48
        return (0...2 * points).map { i in
            let angle = Double(i) / Double(points) * 2 * .pi
            var state = MandoState()
            set(&state, .init(x: sin(angle), y: -cos(angle)))
            return Step(state: state, hold: .milliseconds(40))
        } + [Step(state: MandoState(), hold: .milliseconds(200))]
    }

    /// Released to fully pulled and back.
    private static func ramp(_ set: (inout MandoState, Double) -> Void) -> [Step] {
        let levels = (0...10).map { Double($0) / 10 }
        return (levels + levels.reversed().dropFirst()).map { level in
            var state = MandoState()
            set(&state, level)
            return Step(state: state, hold: .milliseconds(60))
        }
    }
}
