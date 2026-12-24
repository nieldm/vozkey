import SwiftUI

/// Ajustes › Registro de comandos: each finalized phrase, what the model wrote and whether a
/// command ran, newest first, to see which commands are missed.
struct CommandLogView: View {
    @Environment(\.theme) private var theme
    var log = CommandLog.shared

    var body: some View {
        List {
            Section {
                Toggle("Registrar frases", isOn: Binding(get: { log.enabled }, set: { log.enabled = $0 }))
                    .accessibilityIdentifier("commandLogEnabled")
            } footer: {
                Text("""
                Cada frase dicha tras una pausa: lo que escribió el modelo, lo que duró y si fue un comando. \
                Solo se guarda en este iPhone; las últimas \(CommandLog.limit).
                """)
            }
            .themedRow()
            Section {
                if log.entries.isEmpty {
                    Text("Aún no hay frases.")
                        .foregroundStyle(theme.palette.secondaryText)
                }
                ForEach(log.entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.text)
                        if let heard = entry.heard {
                            Text("El modelo oyó: \(heard)")
                                .font(theme.fonts.caption)
                                .foregroundStyle(theme.palette.secondaryText)
                        }
                        Text(([entry.date.formatted(date: .omitted, time: .standard)]
                              + [entry.seconds.map { String(format: "%.1f s", $0) }].compactMap { $0 }
                              + [entry.outcome.word]).joined(separator: " · "))
                            .font(theme.fonts.caption)
                            .foregroundStyle(color(entry.outcome))
                    }
                }
            }
            .themedRow()
        }
        .navigationTitle("Registro de comandos")
        .toolbar {
            ToolbarItemGroup {
                ShareLink(item: log.export) { Image(systemName: "square.and.arrow.up") }
                    .disabled(log.entries.isEmpty)
                    .accessibilityLabel("Compartir")
                Button("Borrar", systemImage: "trash", action: log.clear)
                    .disabled(log.entries.isEmpty)
                    .accessibilityIdentifier("commandLogClear")
            }
        }
        .themedScreen()
    }

    private func color(_ outcome: CommandCandidate.Outcome) -> Color {
        switch outcome {
        case .ran, .call: .green
        case .noPause: .orange
        case .text: theme.palette.secondaryText
        }
    }
}
