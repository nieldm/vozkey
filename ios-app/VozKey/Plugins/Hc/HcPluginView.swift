import SwiftUI

extension HcPlugin {
    func settingsView() -> AnyView { AnyView(HcPluginView(plugin: self)) }
}

/// The plugin's screen: the state of the connection, the row to the «Conexión» screen, and the
/// Agentes by machine, each opening its sheet.
private struct HcPluginView: View {
    @Bindable var plugin: HcPlugin
    @State private var editing: HcTerminal?
    @State private var creating = false

    var body: some View {
        Section("Conexión") {
            HcStatusCard(plugin: plugin)
                .sheet(item: $editing) { HcAgentSheet(plugin: plugin, agent: $0) }
            if plugin.connection != .notConfigured {
                NavigationLink {
                    HcConnectionView(plugin: plugin)
                } label: {
                    LabeledContent("Mac, usuario y clave", value: plugin.core.isEmpty ? plugin.host : plugin.core)
                }
                .accessibilityIdentifier("hcConnectionRow")
            }
        }
        Section {
            Picker("Avisos hablados", selection: $plugin.notices) {
                Text("Cuando te necesitan").tag(HcNotices.attention)
                Text("Todos").tag(HcNotices.all)
                Text("Ninguno").tag(HcNotices.none)
            }
            .accessibilityIdentifier("hcNotices")
        } footer: {
            Text("""
                «Cuando te necesitan»: un Agente espera tu respuesta o dio un error. Con «Todos», también cuando termina. \
                Los demás avisos se ven en la línea de estado; en una Llamada se sigue cada cambio.
                """)
        }
        if plugin.connection != .notConfigured {
            Section {
                Button("Nuevo agente", systemImage: "plus") { creating = true }
                    .disabled(plugin.connection == .connecting)
                    .accessibilityIdentifier("hcNewAgent")
                    .sheet(isPresented: $creating) { HcNewAgentSheet(plugin: plugin) }
                NavigationLink("Instrucciones para agentes nuevos") { HcInstructionsView(plugin: plugin) }
                    .accessibilityIdentifier("hcInstructionsRow")
                NavigationLink("Preparar el encargo") { HcBriefView(plugin: plugin) }
                    .accessibilityIdentifier("hcBriefRow")
            }
        }
        if plugin.connection == .notConfigured {
            Section {} footer: { Text("Los Agentes aparecen aquí al conectar.") }
        } else if plugin.agentsByMachine.isEmpty {
            Section {
                Text("Los Agentes aparecen aquí al conectar.").foregroundStyle(.secondary)
                    .accessibilityIdentifier("hcNoAgents")
            }
        } else {
            ForEach(plugin.agentsByMachine, id: \.name) { machine in
                Section(machine.name) {
                    ForEach(machine.agents, id: \.address) { agent in row(agent) }
                }
                .opacity(stale ? 0.5 : 1)
            }
        }
    }

    /// The list is the last known one while connecting or after an error.
    private var stale: Bool {
        switch plugin.connection {
        case .connecting, .failed: true
        default: false
        }
    }

    private func row(_ agent: HcTerminal) -> some View {
        Button {
            editing = agent
        } label: {
            HStack(spacing: 10) {
                Circle().fill(Self.color(agent.status?.state)).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(agent.voiceName ?? agent.realName).foregroundStyle(.primary)
                    if agent.voiceName != nil {
                        Text(agent.realName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if plugin.clashes[agent.address] != nil {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        .accessibilityLabel("Choca con un hueco")
                        .accessibilityIdentifier("hcClash-\(agent.address)")
                }
                Text(stale ? "—" : HcSpeech.shownState(agent.status?.state ?? ""))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
        }
        .disabled(plugin.connection == .connecting)
        .accessibilityIdentifier("hcAgent-\(agent.address)")
    }

    static func color(_ state: String?) -> Color {
        switch state {
        case "working": .orange
        case "blocked", "error": .red
        case "done": .green
        default: .gray
        }
    }
}

/// The state of the connection, with what can be done from it.
private struct HcStatusCard: View {
    let plugin: HcPlugin

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch plugin.connection {
            case .notConfigured:
                Text("Sin configurar").bold()
                Text("Indica el Mac y copia la clave de este iPhone en él.").font(.footnote).foregroundStyle(.secondary)
                NavigationLink("Configurar conexión") { HcConnectionView(plugin: plugin) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("hcConfigure")
            case .idle:
                HStack(spacing: 8) {
                    Circle().fill(.gray).frame(width: 9, height: 9)
                    Text("Sin conectar").bold()
                }
                Text(plugin.host).font(.footnote).foregroundStyle(.secondary)
                Button("Conectar", systemImage: "bolt.horizontal") { Task { await plugin.testConnection() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("hcConnect")
            case .connecting:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Conectando con \(plugin.core.isEmpty ? plugin.host : plugin.core)…").bold()
                }
                Text(plugin.host).font(.footnote).foregroundStyle(.secondary)
                Button("Conectando…") {}.buttonStyle(.bordered).disabled(true)
            case .connected(let at):
                HStack(spacing: 8) {
                    Circle().fill(.green).frame(width: 9, height: 9)
                    Text("Conectado a \(plugin.core)").bold()
                }
                Text(summary(at)).font(.footnote).foregroundStyle(.secondary)
            case .failed(let problem):
                HStack(spacing: 8) {
                    Circle().fill(.red).frame(width: 9, height: 9)
                    Text("No se pudo conectar").bold()
                }
                Text(problem.reason).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("hcStatusReason")
                // «Ver conexión» is the «Mac, usuario y clave» row just below: a link in this row would take it whole.
                Button("Reintentar", systemImage: "arrow.clockwise") { Task { await plugin.testConnection() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("hcRetry")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hcStatus")
    }

    private func summary(_ at: Date) -> String {
        let agents = plugin.agentsByMachine
        let count = agents.reduce(0) { $0 + $1.agents.count }
        let ago = at.formatted(.relative(presentation: .named))
        return String(localized: "\(count) Agentes en \(agents.count) máquinas · \(ago)")
    }
}

extension HcTerminal: Identifiable {
    var id: String { address }
}
