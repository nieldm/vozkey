import Foundation
import Observation

/// The game-pad controls around the mic on the main screen. Each one runs a pad button.
enum QuickSlot: String, Codable, CaseIterable, Sendable {
    case up, down, left, right, a, b

    var name: String {
        switch self {
        case .up: String(localized: "Arriba")
        case .down: String(localized: "Abajo")
        case .left: String(localized: "Izquierda")
        case .right: String(localized: "Derecha")
        case .a: "A"
        case .b: "B"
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
        }
    }
}

/// A named set of quick-control assignments; a slot not set uses its default.
struct QuickLayout: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var assigned: [QuickSlot: PadButton] = [:]
}

/// The quick-control layouts and which one the main screen uses.
@Observable
final class QuickControls {
    static let shared = QuickControls()
    static let legacyKey = "VozKeyQuick.v1"
    private let defaults: UserDefaults
    private let key: String

    private struct Saved: Codable {
        var layouts: [QuickLayout]
        var activeID: UUID
    }

    private var saved: Saved {
        didSet {
            if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: key) }
        }
    }

    init(defaults: UserDefaults = .standard, key: String = "VozKeyQuick.v2") {
        self.defaults = defaults
        self.key = key
        if let data = defaults.data(forKey: key), let s = try? JSONDecoder().decode(Saved.self, from: data), !s.layouts.isEmpty {
            saved = s
        } else {
            let old = defaults.data(forKey: Self.legacyKey).flatMap { try? JSONDecoder().decode([QuickSlot: PadButton].self, from: $0) }
            let first = QuickLayout(name: String(localized: "Principal"), assigned: old ?? [:])
            saved = Saved(layouts: [first], activeID: first.id)
        }
    }

    var layouts: [QuickLayout] { saved.layouts }
    var active: QuickLayout { saved.layouts.first { $0.id == saved.activeID } ?? saved.layouts[0] }
    private var activeIndex: Int { saved.layouts.firstIndex { $0.id == active.id }! }

    func button(_ slot: QuickSlot) -> PadButton { active.assigned[slot] ?? slot.defaultButton }
    func isDefault(_ slot: QuickSlot) -> Bool { active.assigned[slot] == nil }
    func assign(_ button: PadButton?, to slot: QuickSlot) { saved.layouts[activeIndex].assigned[slot] = button }

    func select(_ id: QuickLayout.ID) {
        if saved.layouts.contains(where: { $0.id == id }) { saved.activeID = id }
    }

    func add(name: String) { insert(QuickLayout(name: name)) }
    func duplicateActive() { insert(QuickLayout(name: String(localized: "Copia de \(active.name)"), assigned: active.assigned)) }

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
