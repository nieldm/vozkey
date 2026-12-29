import SwiftUI

/// Ajustes → «Almacenamiento»: what VozKey takes, by part, with a way to free each one, and
/// «Liberar espacio» for everything that comes back by itself.
struct StorageView: View {
    private let speech = Libraries.speech
    private let polish = Libraries.polish
    private let kitten = Libraries.kitten
    @State private var caches: Int64 = 0
    @State private var app: Int64 = 0
    @State private var history: Int64 = 0
    @State private var chatBytes: Int64 = 0
    @State private var confirmingFree = false
    @State private var confirmingHistory = false
    @State private var confirmingChats = false
    private let chats = AgentChatStore.shared
    private let vozkey = AyudanteChatStore.shared
    @State private var deleting: String?

    private var speechInUse: SpeechModel { DictationSettings.shared.model }
    private var polishInUse: PolishModel? { PostProcessor.shared.enabled ? PostProcessor.shared.model : nil }
    private var speechModels: [SpeechModel] { SpeechModel.allCases.filter { speech.sizes[$0] != nil } }
    private var polishModels: [PolishModel] { PolishModel.allCases.filter { polish.sizes[$0] != nil } }
    private var kittenInUse: Bool { VoiceSettings.shared.engine == .kitten }
    private var models: Int64 {
        speechModels.reduce(0) { $0 + (speech.sizes[$1] ?? 0) } + polishModels.reduce(0) { $0 + (polish.sizes[$1] ?? 0) }
            + (kitten.sizes[.nano] ?? 0)
    }
    /// What «Liberar espacio» removes.
    private var freeable: Int64 {
        caches + speechModels.filter { $0 != speechInUse }.reduce(0) { $0 + (speech.sizes[$1] ?? 0) }
            + polishModels.filter { $0 != polishInUse }.reduce(0) { $0 + (polish.sizes[$1] ?? 0) }
            + (kittenInUse ? 0 : kitten.sizes[.nano] ?? 0)
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Total", value: StorageUsage.text(app + models + caches + history + chatBytes))
                    .accessibilityIdentifier("storageTotal")
                Button("Liberar \(StorageUsage.text(freeable))", systemImage: "sparkles") { confirmingFree = true }
                    .disabled(freeable == 0)
                    .accessibilityIdentifier("storageFree")
            } footer: {
                Text("Borra las cachés y los modelos que no usas. El historial y los modelos elegidos se quedan.")
            }
            Section("Modelos") {
                if speechModels.isEmpty && polishModels.isEmpty && kitten.sizes[.nano] == nil { Text("Ningún modelo descargado").foregroundStyle(.secondary) }
                ForEach(speechModels) { model in
                    row(model.name, speech.sizes[model] ?? 0, inUse: model == speechInUse, id: "speech-\(model.rawValue)") {
                        await speech.delete(model)
                    }
                }
                ForEach(polishModels) { model in
                    row(model.name, polish.sizes[model] ?? 0, inUse: model == polishInUse, id: "polish-\(model.rawValue)") {
                        await polish.delete(model)
                    }
                }
                if let size = kitten.sizes[.nano] {
                    row(KittenVoiceModel.nano.name, size, inUse: kittenInUse, id: "voice-kitten") { await kitten.delete(.nano) }
                }
            }
            Section {
                LabeledContent("Cachés", value: StorageUsage.text(caches))
                Button("Borrar cachés", systemImage: "trash") {
                    StorageUsage.empty(StorageUsage.caches)
                    StorageUsage.empty(StorageUsage.temporary)
                    measure()
                }
                .disabled(caches == 0)
                .accessibilityIdentifier("storageCaches")
            } footer: {
                Text("Incluye la copia de Parakeet preparada para el Neural Engine: se rehace sola, y el primer dictado después tarda más.")
            }
            Section {
                LabeledContent("Historial", value: StorageUsage.text(history))
                Button("Borrar historial", systemImage: "trash", role: .destructive) { confirmingHistory = true }
                    .disabled(HistoryStore.shared.items.isEmpty)
                    .accessibilityIdentifier("storageHistory")
            }
            Section {
                LabeledContent("\(conversations) conversaciones", value: StorageUsage.text(chatBytes))
                    .accessibilityIdentifier("storageChatsSize")
                Button("Borrar conversaciones", systemImage: "trash", role: .destructive) { confirmingChats = true }
                    .disabled(conversations == 0)
                    .accessibilityIdentifier("storageChats")
            } header: {
                Text("Conversaciones")
            } footer: {
                Text("Lo hablado con VozKey y con los Agentes, solo en este iPhone.")
            }
            Section {
                LabeledContent("La app", value: StorageUsage.text(app))
            } footer: {
                Text("iOS puede contar más que este total: archivos temporales del sistema que la app no ve ni puede borrar.")
            }
        }
        .navigationTitle("Almacenamiento")
        .onAppear(perform: measure)
        .confirmationDialog("¿Liberar \(StorageUsage.text(freeable))?", isPresented: $confirmingFree, titleVisibility: .visible) {
            Button("Liberar", role: .destructive) { Task { await freeSpace() } }
        } message: {
            Text("Los modelos que no usas se pueden volver a descargar.")
        }
        .confirmationDialog("¿Borrar el historial?", isPresented: $confirmingHistory, titleVisibility: .visible) {
            Button("Borrar historial", role: .destructive) {
                HistoryStore.shared.clear()
                measure()
            }
        }
        .confirmationDialog("¿Borrar las conversaciones?", isPresented: $confirmingChats, titleVisibility: .visible) {
            Button("Borrar conversaciones", role: .destructive) {
                // A live Agente keeps who it is and goes back to «Sin llamar»; a finished one goes.
                if let hc = PluginRegistry.shared.plugin("hc") as? HcPlugin { hc.forgetAll() } else { chats.deleteAll() }
                vozkey.clear()
                measure()
            }
            .accessibilityIdentifier("storageChatsConfirm")
        } message: {
            Text("Los Agentes que siguen vivos se quedan, sin mensajes.")
        }
    }

    private func row(_ name: String, _ bytes: Int64, inUse: Bool, id: String, delete: @escaping () async -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                if inUse { Text("En uso: habrá que descargarlo otra vez").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(StorageUsage.text(bytes)).foregroundStyle(.secondary)
            Button(role: .destructive) {
                deleting = id
                Task {
                    await delete()
                    deleting = nil
                }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(deleting != nil)
            .accessibilityLabel("Borrar \(name)")
            .accessibilityIdentifier("storageDelete-\(id)")
        }
    }

    private func freeSpace() async {
        for model in speechModels where model != speechInUse { await speech.delete(model) }
        for model in polishModels where model != polishInUse { await polish.delete(model) }
        if !kittenInUse, kitten.sizes[.nano] != nil { await kitten.delete(.nano) }
        StorageUsage.empty(StorageUsage.caches)
        StorageUsage.empty(StorageUsage.temporary)
        measure()
    }

    /// The chats with something said, VozKey's too.
    private var conversations: Int { chats.chats.filter { !$0.messages.isEmpty }.count + (vozkey.messages.isEmpty ? 0 : 1) }

    private func measure() {
        chatBytes = chats.byteSize + vozkey.byteSize
        caches = StorageUsage.size(of: StorageUsage.caches) + StorageUsage.size(of: StorageUsage.temporary)
        app = StorageUsage.size(of: StorageUsage.app)
        history = StorageUsage.size(of: .applicationSupportDirectory.appending(path: "History.jsonl"))
    }
}
