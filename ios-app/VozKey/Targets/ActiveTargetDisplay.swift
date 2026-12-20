import Foundation

/// What the toolbar and the Live Activity show for the board's active target.
struct ActiveTargetDisplay: Equatable {
    var icon: String
    var name: String
    var symbol: String

    init(status: VozKeyProtocol.Status?, targets: [VozKeyProtocol.Target]) {
        guard let active = status?.activeTarget else {
            self.init(icon: "", name: String(localized: "Sin destino"), symbol: "keyboard")
            return
        }
        if active == VozKeyProtocol.broadcastTarget {
            self.init(icon: "", name: String(localized: "Todos"), symbol: "dot.radiowaves.left.and.right")
        } else if let t = targets.first(where: { $0.id == active }) {
            let base = t.name.isEmpty ? (t.isUSB ? "USB" : String(localized: "Hueco \(t.id + 1)")) : t.name
            self.init(icon: t.icon, name: base, symbol: t.isUSB ? "cable.connector" : "keyboard")
        } else {
            self.init(icon: "", name: String(localized: "Sin destino"), symbol: "keyboard")
        }
    }

    init(icon: String, name: String, symbol: String) {
        self.icon = icon
        self.name = name
        self.symbol = symbol
    }
}
