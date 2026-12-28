import SwiftUI

/// The quick controls around the mic: the cross and A/B run buttons from the panel.
/// While listening, a small ✕ on the mic closes without sending, and a small bin discards what was
/// heard and keeps listening.
struct MicPadView: View {
    let phase: Dictation.Phase
    let link: any BoardLink
    var processing = false
    let run: (PadButton) -> Void
    let toggle: () -> Void
    let cancel: () -> Void
    var discard: (() -> Void)?
    var canDiscard = false
    @Environment(\.theme) private var theme

    private var controls: QuickControls { QuickControls.shared }

    var body: some View {
        let distribution = controls.active.distribution
        HStack(alignment: .center) {
            Group {
                switch distribution {
                case .cross: DPadView(controls: controls, pages: PadStore.shared.pages, link: link, run: run)
                case .squares: squares(distribution.left)
                }
            }
            Spacer(minLength: 8)
            VKMicButton(listening: phase == .listening, preparing: phase == .preparing, processing: processing, action: toggle)
                .disabled(phase == .preparing || phase == .finishing)
                .accessibilityLabel(phase == .listening ? "Parar y publicar" : "Dictar")
                .accessibilityIdentifier("micButton")
                .overlay(alignment: .topTrailing) {
                    if phase == .listening {
                        cancelButton.offset(x: 14, y: -14)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if phase == .listening, let discard {
                        discardButton(discard).offset(x: -14, y: -14)
                    }
                }
            Spacer(minLength: 8)
            Group {
                switch distribution {
                case .cross:
                    VStack(spacing: 8) {
                        FaceButton(slot: .a, controls: controls, pages: PadStore.shared.pages, link: link, run: run)
                            .offset(x: 18)
                        FaceButton(slot: .b, controls: controls, pages: PadStore.shared.pages, link: link, run: run)
                            .offset(x: -18)
                    }
                    .frame(width: 120)
                case .squares: squares(distribution.right)
                }
            }
        }
    }

    private func squares(_ slots: [QuickSlot]) -> some View {
        SquaresView(slots: slots, controls: controls, pages: PadStore.shared.pages, link: link, run: run)
    }

    private func discardButton(_ discard: @escaping () -> Void) -> some View {
        Button(action: discard) {
            Image(systemName: "delete.left")
                .font(.footnote.weight(.bold))
                .foregroundStyle(theme.palette.text)
                .frame(width: 34, height: 34)
                .background(Circle().fill(theme.palette.surface))
                .overlay(Circle().stroke(theme.palette.border, lineWidth: theme.borderWidth))
        }
        .buttonStyle(.plain)
        .disabled(!canDiscard)
        .opacity(canDiscard ? 1 : 0.4)
        .accessibilityLabel("Descartar")
        .accessibilityIdentifier("discardButton")
    }

    private var cancelButton: some View {
        Button(action: cancel) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.bold))
                .foregroundStyle(theme.palette.text)
                .frame(width: 34, height: 34)
                .background(Circle().fill(theme.palette.surface))
                .overlay(Circle().stroke(theme.palette.border, lineWidth: theme.borderWidth))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cerrar sin publicar")
        .accessibilityIdentifier("cancelButton")
    }
}
