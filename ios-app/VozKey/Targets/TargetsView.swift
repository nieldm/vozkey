import SwiftUI

/// Where dictation goes: every computer in one list, the chosen one marked. Tapping a row
/// chooses it; its editor holds the name, icon, typing and connection settings.
struct TargetsView: View {
    let link: any BoardLink
    @State private var error: String?
    @State private var editing: UInt8?
    @State private var switcher = TargetSwitch()
    @Environment(\.theme) private var theme

    private typealias P = VozKeyProtocol

    private var shown: [P.Target] { link.targets.filter { $0.paired || $0.isUSB } }
    private var freeSlots: Int { link.targets.filter { !$0.paired && !$0.isUSB }.count }
    private var active: UInt8 { link.status?.activeTarget ?? P.broadcastTarget }

    var body: some View {
        if link.hasBoard {
            list
        } else {
            ContentUnavailableView("Sin placa", systemImage: "cable.connector.slash",
                                   description: Text("""
                                       Los Destinos son los Ordenadores emparejados con la placa VozKey. Enciéndela y la app se conecta sola. \
                                       Sin placa, un Mac con la app de VozKey puede ser Destino por la red: empareja el Mac en Ajustes.
                                       """))
                .accessibilityIdentifier("targetsNoBoard")
                .themedScreen()
                .navigationTitle("Destinos")
        }
    }

    private var list: some View {
        List {
            if link.targets.isEmpty {
                Text("Esperando a la placa…")
                    .foregroundStyle(theme.palette.secondaryText)
                    .themedRow()
            } else {
                Section("Escribir en") {
                    choice(P.broadcastTarget) {
                        TargetRowLabel(icon: "", title: String(localized: "Todos los conectados"),
                                       detail: switcher.pending == P.broadcastTarget ? String(localized: "Cambiando…")
                                           : String(localized: "Lo que dictes llega a cada equipo conectado"), connected: nil)
                    }
                    if let message = switchMessage {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(theme.fonts.caption)
                            .foregroundStyle(theme.palette.warning)
                            .accessibilityIdentifier("targetSwitchError")
                    }
                    ForEach(shown) { t in
                        HStack(spacing: 12) {
                            choice(t.id) {
                                TargetRowLabel(icon: t.icon, title: t.title,
                                               detail: detail(t), connected: t.connected)
                            }
                            Button("Editar \(t.label)", systemImage: "slider.horizontal.3") { editing = t.id }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(theme.palette.secondaryText)
                                .accessibilityIdentifier("edit-\(t.id)")
                        }
                    }
                }
                .themedRow()
            }
            if link.onNetworkMac {
                Section {
                    Text("""
                        Sin placa solo está el Mac por la red. Para emparejar otros equipos, enciende la placa VozKey: \
                        cuando se conecta, la app vuelve a ella.
                        """)
                        .font(theme.fonts.caption)
                        .foregroundStyle(theme.palette.secondaryText)
                        .accessibilityIdentifier("networkMacPairing")
                }
                .themedRow()
            } else {
                pairing
            }
            if let error {
                Text(error).foregroundStyle(theme.palette.recording).font(theme.fonts.caption)
                    .themedRow()
            }
        }
        .themedScreen()
        .navigationTitle("Destinos")
        .navigationDestination(item: $editing) { id in
            TargetEditor(link: link, id: id)
        }
    }

    private var pairing: some View {
        Section {
            if let status = link.status, status.pairingOpen {
                PairingCountdown(status: status)
                    .foregroundStyle(theme.palette.warning)
                    .accessibilityIdentifier("pairingCountdown")
            } else {
                Button("Emparejar equipo nuevo", systemImage: "plus") { send(P.openPairing()) }
                    .disabled(!link.targets.isEmpty && freeSlots == 0)
                    .accessibilityIdentifier("openPairing")
            }
        } footer: {
            Text(pairingFooter)
        }
        .themedRow()
    }

    /// A row that makes `id` the active target, with a check on the active one. While a
    /// switch runs, its row shows progress and the others wait.
    private func choice(_ id: UInt8, @ViewBuilder label: () -> some View) -> some View {
        let pending = switcher.pending == id
        return Button { choose(id) } label: {
            HStack(spacing: 12) {
                label()
                Spacer(minLength: 8)
                if pending {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "checkmark")
                        .foregroundStyle(theme.palette.accent)
                        .opacity(active == id && !switcher.isBusy ? 1 : 0)
                        .accessibilityHidden(active != id)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(switcher.isBusy)
        .opacity(switcher.isBusy && !pending ? 0.4 : 1)
        .accessibilityAddTraits(active == id ? .isSelected : [])
        .accessibilityIdentifier("target-\(id)")
    }

    private func choose(_ id: UInt8) {
        guard id != active || switcher.phase != .idle else { return }
        Task {
            await switcher.choose(id, link: link) {
                TargetSwitch.Board(active: link.status?.activeTarget,
                                   connected: link.targets.first { $0.id == id }?.connected)
            }
        }
    }

    /// What went wrong with the last switch, if it did.
    private var switchMessage: String? {
        switch switcher.phase {
        case .failed(let message): String(localized: "No se pudo cambiar de destino: \(message)")
        case .noAnswer: String(localized: "La placa no confirmó el cambio. Vuelve a intentarlo.")
        case .didNotWake(let id):
            String(localized: "\(link.targets.first { $0.id == id }?.title ?? String(localized: "El equipo")) no despertó. ¿Está encendido y cerca?")
        default: nil
        }
    }

    /// State, then the app in front when its client reports one.
    private func detail(_ t: P.Target) -> String {
        switch switcher.phase {
        case .switching(t.id): return String(localized: "Cambiando…")
        case .waking(t.id): return String(localized: "Despertando…")
        default: break
        }
        let state = t.connected ? String(localized: "Conectado")
            : t.isUSB ? String(localized: "Desenchufado")
            : t.wakeOnly ? String(localized: "Dormido, despierta al dictarle")
            : String(localized: "Dormido, despierta al elegirlo")
        guard t.connected, let app = link.appInFront(slot: t.id) else { return state }
        return "\(state) · \(app)"
    }

    private var pairingFooter: String {
        let total = Int(P.slotCount)
        let live = String(localized: "\(P.liveSlots) se mantienen conectados; al elegir uno dormido se duerme el que lleva más tiempo sin usarse")
        return freeSlots == 0 && !link.targets.isEmpty
            ? String(localized: "Los \(total) huecos están ocupados. Olvida un equipo para emparejar otro. \(live).")
            : String(localized: "\(freeSlots) de \(total) huecos libres. El emparejamiento dura 60 s. \(live).")
    }

    private func send(_ data: Data) {
        Task {
            do {
                try await link.send(command: data)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Icon, name, state dot and a line of detail: what one target needs in the list.
private struct TargetRowLabel: View {
    let icon: String
    let title: String
    let detail: String
    /// nil: not a computer (the broadcast choice), so no dot.
    let connected: Bool?
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if icon.isEmpty {
                    Image(systemName: connected == nil ? "square.stack.3d.up" : "desktopcomputer")
                        .foregroundStyle(theme.palette.secondaryText)
                } else {
                    Text(icon)
                }
            }
            .font(.title3)
            .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title).foregroundStyle(theme.palette.text)
                    if let connected {
                        Circle()
                            .fill(connected ? theme.palette.success : theme.palette.tertiaryText)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                    }
                }
                Text(detail)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Emparejamiento abierto · Ns". The board's byte 7 is the truth; between
/// notifications the number ticks down locally for display only.
struct PairingCountdown: View {
    let status: VozKeyProtocol.Status
    @State private var receivedAt = Date()

    var body: some View {
        TimelineView(.periodic(from: receivedAt, by: 1)) { context in
            let elapsed = Int(context.date.timeIntervalSince(receivedAt))
            let left = max(0, Int(status.pairingSecondsLeft) - elapsed)
            Label("Emparejamiento abierto · \(left)s", systemImage: "antenna.radiowaves.left.and.right")
                .monospacedDigit()
        }
        .onChange(of: status, initial: true) { receivedAt = Date() }
    }
}
