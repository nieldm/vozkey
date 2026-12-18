import SwiftUI

extension VozKeyLink {
    /// The slot a Botón de mando goes to: the active target when it is one slot, else nil.
    var mandoSlot: UInt8? {
        guard let active = status?.activeTarget, active < VozKeyProtocol.Target.count - 1 else { return nil }
        return active
    }
}

/// The style of a pad button. A Botón de mando holds its Mando button while the finger is on it.
struct PadButtonStyle: ButtonStyle {
    /// Nil while editing: a press then only opens the editor.
    let button: PadButton?
    let link: VozKeyLink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed && button?.isMando == true ? 0.6 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in
                guard case .mando(let mando) = button?.action else { return }
                Task { @MainActor in
                    if pressed, let slot = link.mandoSlot {
                        await MandoRunner.shared.press(mando, slot: slot, link: link)
                    } else if !pressed {
                        await MandoRunner.shared.release(mando, link: link)
                    }
                }
            }
    }
}
