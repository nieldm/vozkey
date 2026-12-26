import SwiftUI

/// «Nuevo agente»: the folder, from those where Agentes run, and an optional first task. The name is
/// picked by VozKey and told to the Agente.
struct HcNewAgentSheet: View {
    let plugin: HcPlugin
    @Environment(\.dismiss) private var dismiss
    @State private var folder = ""
    @State private var task = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Carpeta", selection: $folder) {
                        ForEach(plugin.folders, id: \.self) { Text(($0 as NSString).lastPathComponent).tag($0) }
                    }
                    .accessibilityIdentifier("hcNewAgentFolder")
                } footer: {
                    Text(folder)
                }
                Section {
                    TextField("Opcional", text: $task, axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityIdentifier("hcNewAgentTask")
                } header: {
                    Text("Primera tarea")
                } footer: {
                    Text("VozKey le pone un nombre de persona y se lo dice al arrancar. También: «contratar agente en vozkey para …».")
                }
                if case .failed(let problem) = plugin.createState {
                    Section { Text(problem.reason).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Nuevo agente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crear") {
                        Task {
                            if (try? await plugin.createAgent(in: folder.isEmpty ? nil : folder, task: task)) != nil { dismiss() }
                        }
                    }
                    .disabled(plugin.createState.isRunning)
                    .accessibilityIdentifier("hcNewAgentCreate")
                }
            }
            .onAppear {
                folder = plugin.folders.first ?? ""
                plugin.createState = .idle
            }
        }
    }
}

/// «Instrucciones para agentes nuevos»: `{nombre}` and `{idioma}` are filled in when one starts.
struct HcInstructionsView: View {
    @Bindable var plugin: HcPlugin
    @State private var text = ""

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 320)
                    .accessibilityIdentifier("hcInstructions")
            } footer: {
                Text("{nombre} es el nombre que VozKey le pone; {idioma}, el idioma del dictado.")
            }
            Section {
                Button("Restaurar el texto original") { text = plugin.english ? HcNewAgent.englishInstructions : HcNewAgent.spanishInstructions }
            }
        }
        .navigationTitle("Instrucciones")
        .onAppear { text = plugin.instructionsText }
        .onDisappear {
            let original = plugin.english ? HcNewAgent.englishInstructions : HcNewAgent.spanishInstructions
            plugin.instructions = text == original ? "" : text
        }
    }
}
