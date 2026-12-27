import SwiftUI

/// The Ayudante's answer on the main screen, with the command it proposes and Ejecutar / Cancelar.
struct AyudanteCard: View {
    @Environment(\.theme) private var theme
    let proposal: AyudanteProposal
    var steps: [AyudanteStep] = []
    let run: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("VozKey", systemImage: "sparkles")
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
            AyudanteSteps(steps: steps)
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

/// The card while the Ayudante works: what it has done, a question when it needs a «sí», and Detener.
struct AyudanteRunCard: View {
    @Environment(\.theme) private var theme
    let ayudante: Ayudante

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("VozKey", systemImage: "sparkles")
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
            AyudanteSteps(steps: ayudante.steps)
            if let title = ayudante.asking {
                Text("¿\(title)?")
                    .accessibilityIdentifier("ayudanteAsks")
                HStack {
                    Button("No", role: .cancel) { ayudante.confirmStep(false) }
                        .accessibilityIdentifier("ayudanteNo")
                    Spacer()
                    Button("Sí") { ayudante.confirmStep(true) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("ayudanteYes")
                }
                Text("También puedes decir «sí» o «no».")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
            } else {
                HStack {
                    ProgressView()
                    Spacer()
                    Button("Detener", systemImage: "stop.fill") { ayudante.stop() }
                        .accessibilityIdentifier("ayudanteStop")
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).stroke(theme.palette.secondaryText.opacity(0.4)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ayudanteRunCard")
    }
}

private struct AyudanteSteps: View {
    @Environment(\.theme) private var theme
    let steps: [AyudanteStep]

    var body: some View {
        ForEach(steps) { step in
            Label {
                Text(step.title).lineLimit(2)
            } icon: {
                switch step.state {
                case .running: Image(systemName: step.symbol)
                case .done: Image(systemName: "checkmark").foregroundStyle(.green)
                case .failed: Image(systemName: "xmark").foregroundStyle(.red)
                }
            }
            .font(theme.fonts.caption)
        }
    }
}
