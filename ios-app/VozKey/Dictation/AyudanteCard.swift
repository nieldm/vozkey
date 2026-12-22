import SwiftUI

/// The Ayudante's answer on the main screen, with the command it proposes and Ejecutar / Cancelar.
struct AyudanteCard: View {
    @Environment(\.theme) private var theme
    let proposal: AyudanteProposal
    let run: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("VozKey", systemImage: "sparkles")
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
            Text(proposal.answer)
                .accessibilityIdentifier("ayudanteAnswer")
            if let title = proposal.title {
                Text(title)
                    .font(theme.fonts.caption)
                    .accessibilityIdentifier("ayudanteCommand")
                HStack {
                    Button("Cancelar", role: .cancel, action: cancel)
                        .accessibilityIdentifier("ayudanteCancel")
                    Spacer()
                    Button("Ejecutar", systemImage: "play.fill", action: run)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("ayudanteRun")
                }
                Text("También puedes decir «sí» o «no».")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
            } else {
                Button("Cerrar", action: cancel)
                    .accessibilityIdentifier("ayudanteCancel")
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).stroke(theme.palette.secondaryText.opacity(0.4)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ayudanteCard")
    }
}
