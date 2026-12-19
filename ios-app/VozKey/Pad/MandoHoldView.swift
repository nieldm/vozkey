import SwiftUI

extension VozKeyLink {
    /// The target a Botón de mando goes to: the active one when it is a single computer, else nil.
    var mandoSlot: UInt8? {
        guard let active = status?.activeTarget, VozKeyProtocol.isSingleTarget(active) else { return nil }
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
                if pressed, let slot = link.mandoSlot {
                    MandoRunner.shared.press(mando, slot: slot, link: link)
                } else if !pressed {
                    MandoRunner.shared.release(mando, link: link)
                }
            }
    }
}
