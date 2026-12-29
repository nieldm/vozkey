import SwiftUI

/// One Agente: its «Nombre para la voz» and its «Voz», saved with «Guardar», the clash with a hueco explained,
/// and where it runs. The sheet stays open on an error and closes when the name is saved.
struct HcAgentSheet: View {
    let plugin: HcPlugin
    let agent: HcTerminal
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// Nil: Automática.
    @State private var timbre: PluginVoice?

    private var state: HcActionState { plugin.voiceNameState }
    private var project: String {
        agent.place.flatMap { $0.components(separatedBy: " / ").first }.map { $0.trimmingCharacters(in: .whitespaces) } ?? "—"
    }
    private var spoken: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? agent.realName : name }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(agent.realName, text: $name)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(state.isRunning)
                        .accessibilityIdentifier("hcVoiceName-\(agent.address)")
                    Picker("Voz", selection: $timbre) {
                        Text("Automática").tag(PluginVoice?.none)
                        ForEach(PluginVoice.all) { Text(plugin.voiceName($0)).tag(Optional($0)) }
                    }
                    .disabled(state.isRunning)
                    .accessibilityIdentifier("hcVoice-\(agent.address)")
                } header: {
                    Text("Nombre para la voz")
                } footer: {
                    footer
                }
                if let hueco = plugin.clashes[agent.address] {
                    Section {
                        Label("""
                            «dile a \(agent.spokenName)» va al hueco «\(hueco)» de la placa. Con otro nombre para la voz se evita; \
                            «dile al agente \(agent.spokenName)» siempre llega al Agente.
                            """,
                              systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.orange)
                            .accessibilityIdentifier("hcClashDetail-\(agent.address)")
                    }
                }
                Section {
                    Button("Llamar", systemImage: "phone.fill") {
                        dismiss()
                        Task { await plugin.startCall(agent.address) }
                    }
                    .disabled(agent.state != "live")
                    .accessibilityIdentifier("hcCall-\(agent.address)")
                } footer: {
                    Text("Todo lo que digas va a este Agente y sus respuestas se leen en voz alta. Di «colgar» para terminar.")
                }
                Section {
                    LabeledContent("Terminal", value: agent.address)
                    LabeledContent("Proyecto", value: project)
                    LabeledContent("Estado", value: HcSpeech.shownState(agent.status?.state ?? ""))
                } footer: {
                    Text("Desde el Mac: hc label \(agent.address) voz=\(name.isEmpty ? "<nombre>" : name)\(timbre.map { " timbre=" + $0.rawValue } ?? "")")
                        .font(.caption.monospaced())
                }
            }
            .navigationTitle(agent.realName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }.accessibilityIdentifier("hcAgentCancel")
                }
                ToolbarItem(placement: .confirmationAction) { saveButton }
            }
        }
        .onAppear {
            name = agent.voiceName ?? ""
            timbre = agent.timbre
            plugin.voiceNameState = .idle
        }
        .interactiveDismissDisabled(state.isRunning)
    }

    @ViewBuilder private var footer: some View {
        switch state {
        case .running:
            Text("Poniendo la etiqueta voz=\(name) en el Mac…")
        case .failed(let problem):
            Text("No se guardó: \(problem.reason)").foregroundStyle(.red).accessibilityIdentifier("hcVoiceNameError")
        default:
            Text("""
                Dirás «dile al agente \(spoken) …». Vacío: se usa su nombre. Sus respuestas suenan con su voz; con «Automática», \
                la de su nombre si es uno de los que da VozKey, y si no la de «Respuesta hablada».
                """)
        }
    }

    @ViewBuilder private var saveButton: some View {
        if state.isRunning {
            HStack(spacing: 6) {
                ProgressView()
                Text("Guardando")
            }
            .accessibilityIdentifier("hcAgentSaving")
        } else {
            Button(state == .idle || state == .done ? "Guardar" : "Reintentar") {
                Task { if await plugin.setVoice(name: name, timbre: timbre, of: agent.address) { dismiss() } }
            }
            .bold()
            .disabled(name == (agent.voiceName ?? "") && timbre == agent.timbre && state == .idle)
            .accessibilityIdentifier("hcAgentSave")
        }
    }
}
