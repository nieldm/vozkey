import SwiftUI

/// «Nuevo agente»: the machine, when the core groups others, the folder, from those where Agentes run
/// there, and an optional first task. The name is picked by VozKey and told to the Agente.
struct HcNewAgentSheet: View {
    let plugin: HcPlugin
    @Environment(\.dismiss) private var dismiss
    /// nil: the core.
    @State private var machine: String?
    @State private var folder = ""
    @State private var task = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !plugin.remotes.isEmpty {
                        Picker("Máquina", selection: $machine) {
                            Text(plugin.core.isEmpty ? "Mac" : plugin.core).tag(String?.none)
                            ForEach(plugin.remotes, id: \.self) { Text($0).tag(String?.some($0)) }
                        }
                        .accessibilityIdentifier("hcNewAgentMachine")
                    }
                    Picker("Carpeta", selection: $folder) {
                        ForEach(plugin.folders(on: machine), id: \.self) { Text(($0 as NSString).lastPathComponent).tag($0) }
                    }
                    .accessibilityIdentifier("hcNewAgentFolder")
                } footer: {
                    if folder.isEmpty, let machine {
                        Text("La carpeta de inicio de \(machine)")
                    } else {
                        Text(folder)
                    }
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
                            let task = await plugin.firstMessage(for: task)
                            if (try? await plugin.createAgent(on: machine, in: folder.isEmpty ? nil : folder, task: task)) != nil { dismiss() }
                        }
                    }
                    .disabled(plugin.createState.isRunning)
                    .accessibilityIdentifier("hcNewAgentCreate")
                }
            }
            .onAppear {
                folder = plugin.folders(on: nil).first ?? ""
                plugin.createState = .idle
            }
            .task {
                await plugin.refresh()
                if folder.isEmpty { folder = plugin.folders(on: machine).first ?? "" }
            }
            .onChange(of: machine) { folder = plugin.folders(on: machine).first ?? "" }
        }
    }
}

/// A prompt of the plugin's with a way back to its own text, which is saved as empty so it follows the language.
private struct HcPromptEditor: View {
    @Binding var saved: String
    let original: String
    let note: LocalizedStringKey
    let id: String
    @State private var text = ""

    var body: some View {
        Section {
            TextEditor(text: $text)
                .frame(minHeight: 280)
                .accessibilityIdentifier(id)
        } footer: {
            Text(note)
        }
        .onAppear { text = saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? original : saved }
        .onDisappear { saved = text == original ? "" : text }
        Section {
            Button("Restaurar el texto original") { text = original }
        }
    }
}

/// «Instrucciones para agentes nuevos»: `{nombre}` and `{idioma}` are filled in when one starts.
struct HcInstructionsView: View {
    @Bindable var plugin: HcPlugin

    var body: some View {
        Form {
            HcPromptEditor(saved: $plugin.instructions, original: plugin.defaultInstructions,
                           note: "{nombre} es el nombre que VozKey le pone; {idioma}, el idioma del dictado.", id: "hcInstructions")
        }
        .navigationTitle("Instrucciones")
    }
}

/// «Preparar el encargo»: whether the Pulir model orders a long task, and what it is told.
struct HcBriefView: View {
    @Bindable var plugin: HcPlugin

    var body: some View {
        Form {
            Section {
                Toggle("Preparar el encargo", isOn: $plugin.prepares)
                    .accessibilityIdentifier("hcPrepares")
            } footer: {
                Text("""
                    El modelo elegido en Pulir ordena lo que pides en objetivo, límites y entrega. Tus palabras van siempre debajo. \
                    Las tareas de menos de \(HcBrief.minimumWords) palabras se envían tal cual.
                    """)
            }
            if plugin.prepares {
                HcPromptEditor(saved: $plugin.briefPrompt, original: plugin.defaultBriefPrompt,
                               note: "Lo que se le dice al modelo para escribir el encargo.", id: "hcBriefPrompt")
            }
        }
        .navigationTitle("Preparar el encargo")
    }
}
