import SwiftUI

/// Apps and windows open on each target that has a client. The app in front comes first with
/// its windows; the rest are alphabetical with their windows folded. Swipe an app or a window to
/// save it as a pad button.
struct OpenAppsView: View {
    let link: any BoardLink
    let pages: [PadPage]
    @Binding var status: String
    let add: (PadButton, PadPage.ID) -> Void
    @Environment(\.theme) private var theme
    @State private var expanded: Set<String> = []
    @State private var saving: PadButton?
    @State private var refresher = AppsRefresh()

    /// Targets with a desktop client: it reports its focus, and its app list when asked.
    private var reporting: [VozKeyProtocol.Target] {
        guard link.hasBoard else { return [] }
        return link.targets.filter { link.clients[$0.id] != nil || link.focus[$0.id] != nil }
    }

    /// What the buttons on every page do, to mark apps and windows already saved.
    private var saved: Set<PadAction> {
        Set(pages.flatMap(\.buttons).map(\.action))
    }

    var body: some View {
        List {
            if link.hasBoard { refreshRow.themedRow() }
            ForEach(reporting, id: \.id) { target in
                let apps = link.clients[target.id]?.apps ?? []
                let front = apps.filter(\.active)
                Section {
                    ForEach(front + apps.filter { !$0.active }) { app in
                        appRow(app, slot: target.id)
                        if app.active || expanded.contains(app.id) {
                            ForEach(Array(app.windows.enumerated()), id: \.offset) { i, title in
                                windowRow(app, index: i, title: title, slot: target.id)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text(target.label)
                        Spacer()
                        if let at = link.appsReceived[target.id] {
                            UpdatedAgo(date: at)
                        } else {
                            Text("Sin lista todavía")
                        }
                    }
                }
                .themedRow()
            }
        }
        .refreshable { refresh() }
        .onAppear { refresh() }
        .contentMargins(.bottom, 56, for: .scrollContent)
        .themedScreen()
        .overlay {
            if reporting.isEmpty {
                ContentUnavailableView("Sin apps", systemImage: "macwindow",
                                       description: link.hasBoard ? Text("Abre la app de VozKey en el Mac para ver aquí sus apps y ventanas")
                                           : Text("Sin placa: las apps del Mac llegan a través de la placa VozKey. Enciéndela y la app se conecta sola."))
            }
        }
        .confirmationDialog("Guardar en", isPresented: Binding { saving != nil } set: { if !$0 { saving = nil } },
                            presenting: saving) { button in
            ForEach(pages) { page in
                Button(page.name) { add(button, page.id) }
            }
        }
    }

    /// Desktop clients send their open apps and windows only when asked.
    private func refresh() {
        Task { await refresher.refresh(link: link, ready: link.state == .ready, arrivals: { link.appsArrivals }) }
    }

    private var refreshRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(refresher.phase == .updating ? "Actualizando…" : "Actualizar apps",
                   systemImage: "arrow.clockwise") { refresh() }
                .disabled(refresher.phase == .updating)
                .accessibilityIdentifier("refreshApps")
            refreshStatus
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
                .accessibilityIdentifier("refreshAppsStatus")
        }
    }

    @ViewBuilder private var refreshStatus: some View {
        switch refresher.phase {
        case .idle:
            if let at = link.appsArrivals.received {
                UpdatedAgo(date: at)
            } else {
                Text("Pide la lista de apps al ordenador")
            }
        case .updating:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Esperando la lista del ordenador…")
            }
        case .updated:
            if let at = link.appsArrivals.received {
                UpdatedAgo(date: at)
            }
        case .boardOff:
            Label("La placa no está conectada", systemImage: "exclamationmark.triangle")
        case .failed(let message):
            Label("No se pudo pedir la lista: \(message)", systemImage: "exclamationmark.triangle")
        case .noAnswer:
            Label("El ordenador no respondió. ¿Está abierta la app de VozKey?", systemImage: "clock.badge.questionmark")
        case .incomplete:
            Label("La lista llegó incompleta. Vuelve a intentarlo.", systemImage: "exclamationmark.triangle")
        }
    }

    private func appRow(_ app: ClientState.App, slot: UInt8) -> some View {
        HStack(spacing: 12) {
            Button {
                send(slot, HostAction(kind: .activateApp, argument: app.id), app.name)
            } label: {
                HStack(spacing: 12) {
                    Monogram(name: app.name, id: app.id)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name)
                            .font(theme.fonts.body)
                            .foregroundStyle(theme.palette.text)
                        if app.active {
                            Text("Delante")
                                .font(theme.fonts.caption)
                                .foregroundStyle(theme.palette.accent)
                        }
                    }
                    Spacer(minLength: 8)
                    if saved.contains(PadStore.appButton(app).action) {
                        pin
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !app.active && !app.windows.isEmpty {
                windowsToggle(app)
            }
        }
        .saveActions(PadStore.appButton(app), pages: pages, saving: $saving, add: add, tint: theme.palette.accent)
        .accessibilityIdentifier("app.\(app.name)")
    }

    private var pin: some View {
        Image(systemName: "pin.fill")
            .font(.caption)
            .foregroundStyle(theme.palette.tertiaryText)
            .accessibilityLabel("Guardada")
    }

    /// Folds or unfolds the windows of an app that is not in front.
    private func windowsToggle(_ app: ClientState.App) -> some View {
        Button {
            if expanded.contains(app.id) { expanded.remove(app.id) } else { expanded.insert(app.id) }
        } label: {
            HStack(spacing: 4) {
                Text("\(app.windows.count)").monospacedDigit()
                Image(systemName: expanded.contains(app.id) ? "chevron.up" : "chevron.down")
            }
            .font(theme.fonts.caption)
            .foregroundStyle(theme.palette.secondaryText)
            .padding(.vertical, 6)
            .padding(.leading, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(app.windows.count) ventanas")
    }

    private func windowRow(_ app: ClientState.App, index: Int, title: String, slot: UInt8) -> some View {
        let button = PadStore.windowButton(app, title: title)
        return Button {
            send(slot, HostAction(kind: .focusWindow, argument: "\(app.id)\t\(index)\t\(title)"), title)
        } label: {
            HStack(spacing: 12) {
                Text(title.isEmpty ? String(localized: "Ventana sin título") : title)
                    .font(theme.fonts.caption)
                    .foregroundStyle(title.isEmpty ? theme.palette.tertiaryText : theme.palette.secondaryText)
                    .lineLimit(1)
                    .padding(.leading, Monogram.size + 12) // under the app name
                    .frame(maxWidth: .infinity, alignment: .leading)
                if saved.contains(button.action) {
                    pin
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .saveActions(button, pages: pages, saving: $saving, add: add, tint: theme.palette.accent)
        .listRowSeparator(.hidden, edges: .top)
        .environment(\.defaultMinListRowHeight, 36)
    }

    private func send(_ slot: UInt8, _ action: HostAction, _ label: String) {
        Task {
            do {
                try await PadRunner.host(action, target: slot, link: link)
                status = label
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

private extension View {
    /// Swipe to pick a page, or long-press for one item per page, to save `button` on it.
    func saveActions(_ button: PadButton, pages: [PadPage], saving: Binding<PadButton?>,
                     add: @escaping (PadButton, PadPage.ID) -> Void, tint: Color) -> some View {
        swipeActions(edge: .trailing) {
            Button("Guardar", systemImage: "pin") { saving.wrappedValue = button }
                .tint(tint)
        }
        .contextMenu {
            ForEach(pages) { page in
                Button("Guardar en «\(page.name)»", systemImage: "pin") { add(button, page.id) }
            }
        }
    }
}

/// An app's initial on a small key, like a keycap on the board. The tint comes from the app
/// id, so an app keeps its color; the Retro theme uses its own palette.
struct Monogram: View {
    let name: String
    let id: String
    @Environment(\.theme) private var theme

    static let size: CGFloat = 32
    private static let tints: [Color] = [
        Color(red: 0.36, green: 0.52, blue: 0.80), Color(red: 0.80, green: 0.45, blue: 0.36),
        Color(red: 0.40, green: 0.64, blue: 0.48), Color(red: 0.62, green: 0.48, blue: 0.78),
        Color(red: 0.78, green: 0.62, blue: 0.32), Color(red: 0.42, green: 0.60, blue: 0.68),
    ]

    var body: some View {
        let tint = theme.id == .system
            ? Self.tints[Int(id.utf8.reduce(UInt32(5381)) { ($0 &* 33) &+ UInt32($1) } % UInt32(Self.tints.count))]
            : theme.palette.secondaryText
        Text(name.first.map { String($0).uppercased() } ?? "?")
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(theme.id == .system ? .white : theme.palette.background)
            .frame(width: Self.size, height: Self.size)
            .background(RoundedRectangle(cornerRadius: theme.radius == 0 ? 0 : 8).fill(tint))
            .accessibilityHidden(true)
    }
}

/// How long ago a list arrived, redrawn once a minute.
private struct UpdatedAgo: View {
    let date: Date

    var body: some View {
        TimelineView(.periodic(from: date, by: 60)) { context in
            Text(AppsRefresh.updatedAgo(date, now: context.date))
        }
    }
}
