import SwiftUI

/// The style of a pad button. A Botón de mando holds its Mando button while the finger is on it.
struct PadButtonStyle: ButtonStyle {
    /// Nil while editing: a press then only opens the editor.
    let button: PadButton?
    let link: any BoardLink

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
