import Foundation
import Observation

/// The game-pad controls around the mic on the main screen. Each one runs a pad button.
enum QuickSlot: String, Codable, CaseIterable, Sendable {
    case up, down, left, right, a, b, c, d

    var name: String {
        switch self {
        case .up: String(localized: "Arriba")
        case .down: String(localized: "Abajo")
        case .left: String(localized: "Izquierda")
        case .right: String(localized: "Derecha")
        case .a: "A"
        case .b: "B"
        case .c: "C"
        case .d: "D"
        }
    }

    var defaultButton: PadButton {
        func key(_ title: String, _ symbol: String, _ label: String) -> PadButton {
            PadButton(title: title, symbol: symbol, action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code(label))]))
        }
        return switch self {
        case .up: key("↑", "arrow.up", "↑")
        case .down: key("↓", "arrow.down", "↓")
        case .left: key("←", "arrow.left", "←")
        case .right: key("→", "arrow.right", "→")
        case .a: key("Enter", "return", "Enter")
        case .b: key("Esc", "escape", "Esc")
        case .c: key("Tab", "arrow.right.to.line", "Tab")
        case .d: key(String(localized: "Espacio"), "space", "Space")
        }
    }
}

/// How the quick controls sit around the mic.
enum QuickDistribution: String, Codable, CaseIterable, Identifiable, Sendable {
    case cross, squares

    var id: Self { self }

    var name: String {
        switch self {
        case .cross: String(localized: "Cruz y A/B")
        case .squares: String(localized: "Cuatro cuadrados por lado")
        }
    }

    var left: [QuickSlot] { [.up, .left, .right, .down] }

    var right: [QuickSlot] {
        switch self {
        case .cross: [.a, .b]
        case .squares: [.a, .b, .c, .d]
        }
    }
}

/// A named set of quick-control assignments; a slot not set uses its default.
struct QuickLayout: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var assigned: [QuickSlot: PadButton] = [:]
    var distribution = QuickDistribution.cross

    init(name: String, assigned: [QuickSlot: PadButton] = [:], distribution: QuickDistribution = .cross) {
        self.name = name
        self.assigned = assigned
        self.distribution = distribution
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        assigned = try c.decode([QuickSlot: PadButton].self, forKey: .assigned)
        distribution = try c.decodeIfPresent(QuickDistribution.self, forKey: .distribution) ?? .cross
    }
}

/// The quick-control layouts and which one the main screen uses.
@Observable
final class QuickControls {
    static let shared = QuickControls()
    private let storage: any SettingsStorage

    private struct Saved: Codable {
        var layouts: [QuickLayout]
        var activeID: UUID
    }

    /// One layout, «Principal», with `assigned`.
    private static func fresh(_ assigned: [QuickSlot: PadButton] = [:]) -> Saved {
        let first = QuickLayout(name: String(localized: "Principal"), assigned: assigned)
        return Saved(layouts: [first], activeID: first.id)
    }

    /// v1 kept one set of assignments; it becomes the first layout.
    private static let key = StorageKey("VozKeyQuick", version: 2, default: fresh())
        .migrating(from: "VozKeyQuick.v1", as: [QuickSlot: PadButton].self) { fresh($0) }

    private var saved: Saved {
        didSet { storage[Self.key] = saved }
    }

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        let saved = storage[Self.key]
        self.saved = saved.layouts.isEmpty ? Self.fresh() : saved
    }

    var layouts: [QuickLayout] { saved.layouts }
    var active: QuickLayout { saved.layouts.first { $0.id == saved.activeID } ?? saved.layouts[0] }
    private var activeIndex: Int { saved.layouts.firstIndex { $0.id == active.id }! }

    func button(_ slot: QuickSlot, pages: [PadPage]) -> PadButton {
        guard let assigned = active.assigned[slot] else { return slot.defaultButton }
        return pages.lazy.flatMap(\.buttons).first { $0.id == assigned.id } ?? assigned
    }
    func isDefault(_ slot: QuickSlot) -> Bool { active.assigned[slot] == nil }
    func assign(_ button: PadButton?, to slot: QuickSlot) { saved.layouts[activeIndex].assigned[slot] = button }

    func select(_ id: QuickLayout.ID) {
        if saved.layouts.contains(where: { $0.id == id }) { saved.activeID = id }
    }

    func add(name: String) { insert(QuickLayout(name: name)) }
    func duplicateActive() {
        insert(QuickLayout(name: String(localized: "Copia de \(active.name)"), assigned: active.assigned, distribution: active.distribution))
    }

    func setDistribution(_ distribution: QuickDistribution) { saved.layouts[activeIndex].distribution = distribution }

    func rename(_ id: QuickLayout.ID, to name: String) {
        if let i = saved.layouts.firstIndex(where: { $0.id == id }) { saved.layouts[i].name = name }
    }

    func delete(_ id: QuickLayout.ID) {
        guard saved.layouts.count > 1 else { return }
        saved.layouts.removeAll { $0.id == id }
        if !saved.layouts.contains(where: { $0.id == saved.activeID }) { saved.activeID = saved.layouts[0].id }
    }

    func cycle() { saved.activeID = saved.layouts[(activeIndex + 1) % saved.layouts.count].id }

    private func insert(_ layout: QuickLayout) {
        saved = Saved(layouts: saved.layouts + [layout], activeID: layout.id)
    }
}
