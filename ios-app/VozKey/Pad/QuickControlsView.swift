import SwiftUI

/// The cross on the left of the mic. Each arm runs its assigned button; hold one to change it.
struct DPadView: View {
    let controls: QuickControls
    let pages: [PadPage]
    let link: VozKeyLink
    let run: (PadButton) -> Void
    @Environment(\.theme) private var theme

    private static let arm: CGFloat = 40

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]); arm(.up); Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
            GridRow { arm(.left); hub; arm(.right) }
            GridRow { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]); arm(.down); Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
        }
        .frame(width: Self.arm * 3, height: Self.arm * 3)
        .background {
            if theme.id == .retro {
                Image("RetroDpad").resizable().interpolation(.none)
            }
        }
    }

    private var hub: some View {
        Rectangle()
            .fill(theme.id == .retro ? Color.clear : theme.palette.surface)
            .frame(width: Self.arm, height: Self.arm)
    }

    private func arm(_ slot: QuickSlot) -> some View {
        let button = controls.button(slot)
        let symbol = switch slot {
        case .up: "chevron.up"
        case .down: "chevron.down"
        case .left: "chevron.left"
        default: "chevron.right"
        }
        let off = button.pluginIsOff()
        return Button { if !button.isMando && !off { run(button) } } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.id == .retro ? Color.clear : theme.palette.secondaryText)
                .frame(width: Self.arm, height: Self.arm)
                .background(theme.id == .retro ? Color.clear : theme.palette.surface)
                .clipShape(armShape(slot))
                .contentShape(Rectangle())
        }
        .buttonStyle(PadButtonStyle(button: button, link: link))
        .disabled(button.isMando && link.mandoSlot == nil)
        // A plugin's button stays, dimmed, while the plugin is off, as on the pad.
        .opacity(off ? 0.4 : 1)
        .accessibilityLabel("\(slot.name): \(button.title)")
        .accessibilityIdentifier("quick.\(slot.rawValue)")
        .contextMenu { AssignMenu(slot: slot, controls: controls, pages: pages) }
    }

    /// Rounded only on the outer end, so the five squares read as one cross.
    private func armShape(_ slot: QuickSlot) -> UnevenRoundedRectangle {
        let r: CGFloat = theme.radius == 0 ? 0 : 10
        return switch slot {
        case .up: UnevenRoundedRectangle(topLeadingRadius: r, topTrailingRadius: r)
        case .down: UnevenRoundedRectangle(bottomLeadingRadius: r, bottomTrailingRadius: r)
        case .left: UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r)
        default: UnevenRoundedRectangle(bottomTrailingRadius: r, topTrailingRadius: r)
        }
    }
}

/// A or B on the right of the mic.
struct FaceButton: View {
    let slot: QuickSlot
    let controls: QuickControls
    let pages: [PadPage]
    let link: VozKeyLink
    let run: (PadButton) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let button = controls.button(slot)
        let off = button.pluginIsOff()
        Button { if !button.isMando && !off { run(button) } } label: {
            Group {
                if theme.id == .retro {
                    Image(slot == .a ? "RetroA" : "RetroB").resizable().interpolation(.none)
                } else {
                    Text(slot.name)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .foregroundStyle(theme.palette.text)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Circle().fill(theme.palette.surface))
                }
            }
            .frame(width: 48, height: 48)
            .contentShape(Circle())
        }
        .buttonStyle(PadButtonStyle(button: button, link: link))
        .disabled(button.isMando && link.mandoSlot == nil)
        // A plugin's button stays, dimmed, while the plugin is off, as on the pad.
        .opacity(off ? 0.4 : 1)
        .accessibilityLabel("\(slot.name): \(button.title)")
        .accessibilityIdentifier("quick.\(slot.rawValue)")
        .contextMenu { AssignMenu(slot: slot, controls: controls, pages: pages) }
    }
}

/// Hold a control: pick any button from the pages, or go back to the default.
private struct AssignMenu: View {
    let slot: QuickSlot
    let controls: QuickControls
    let pages: [PadPage]

    var body: some View {
        Text("\(controls.active.name) · \(slot.name): \(controls.button(slot).title)")
        ForEach(pages) { page in
            Menu(page.name) {
                ForEach(page.buttons) { b in
                    Button(b.title, systemImage: b.symbol) { controls.assign(b, to: slot) }
                }
            }
        }
        if !controls.isDefault(slot) {
            Button("Volver a \(slot.defaultButton.title)", systemImage: "arrow.uturn.backward") {
                controls.assign(nil, to: slot)
            }
        }
    }
}

/// The chip above the pad: shows the active layout and switches, adds, renames or deletes layouts.
struct QuickLayoutMenu: View {
    let controls: QuickControls
    @Environment(\.theme) private var theme
    @State private var asking = false
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        Menu {
            Picker("Combinación", selection: Binding(get: { controls.active.id }, set: { controls.select($0) })) {
                ForEach(controls.layouts) { Text($0.name).tag($0.id) }
            }
            Divider()
            Button("Nueva combinación", systemImage: "plus") { ask(renaming: false, "") }
            Button("Duplicar", systemImage: "plus.square.on.square") { controls.duplicateActive() }
            Button("Renombrar…", systemImage: "pencil") { ask(renaming: true, controls.active.name) }
            if controls.layouts.count > 1 {
                Button("Eliminar", systemImage: "trash", role: .destructive) { controls.delete(controls.active.id) }
            }
        } label: {
            Label(controls.active.name, systemImage: "gamecontroller")
                .font(theme.fonts.caption)
        }
        .accessibilityIdentifier("quickLayout")
        .alert(renaming ? "Nombre de la combinación" : "Nueva combinación", isPresented: $asking) {
            TextField("Nombre", text: $name)
            Button("Guardar") { save() }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func ask(renaming: Bool, _ initial: String) {
        self.renaming = renaming
        name = initial
        asking = true
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        if renaming { controls.rename(controls.active.id, to: trimmed) } else { controls.add(name: trimmed) }
    }
}
