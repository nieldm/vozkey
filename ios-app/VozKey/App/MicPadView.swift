import SwiftUI

/// The quick controls around the mic: the cross and A/B run buttons from the panel.
/// While listening, B's place holds "close without sending".
struct MicPadView: View {
    let phase: Dictation.Phase
    let link: VozKeyLink
    var processing = false
    let run: (PadButton) -> Void
    let toggle: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            DPadView(controls: QuickControls.shared, pages: PadStore.shared.pages, link: link, run: run)
            Spacer(minLength: 8)
            VKMicButton(listening: phase == .listening, preparing: phase == .preparing, processing: processing, action: toggle)
                .disabled(phase == .preparing || phase == .finishing)
                .accessibilityLabel(phase == .listening ? "Parar y enviar" : "Dictar")
                .accessibilityIdentifier("micButton")
            Spacer(minLength: 8)
            if phase == .listening {
                VKRoundButton(symbol: "xmark", action: cancel)
                    .accessibilityLabel("Cerrar sin enviar")
                    .accessibilityIdentifier("cancelButton")
                    .frame(width: 120)
            } else {
                VStack(spacing: 8) {
                    FaceButton(slot: .a, controls: QuickControls.shared, pages: PadStore.shared.pages, link: link, run: run)
                        .offset(x: 18)
                    FaceButton(slot: .b, controls: QuickControls.shared, pages: PadStore.shared.pages, link: link, run: run)
                        .offset(x: -18)
                }
                .frame(width: 120)
            }
        }
    }
}
