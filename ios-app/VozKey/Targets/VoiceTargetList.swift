import Foundation

extension VoiceTarget {
    /// Los huecos que Siri puede nombrar: los emparejados y el USB, con su título («Hueco 2» sin nombre).
    static func list(from targets: [VozKeyProtocol.Target]) -> [VoiceTarget] {
        targets.filter { $0.paired || $0.isUSB }.map { VoiceTarget(id: Int($0.id), name: $0.title) }
    }
}
