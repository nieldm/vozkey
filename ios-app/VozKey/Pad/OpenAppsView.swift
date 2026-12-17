import SwiftUI

/// Apps and windows open on each target that has a client. The app in front comes first with
/// its windows; the rest are alphabetical with their windows folded. Swipe an app to save it.
struct OpenAppsView: View {
    let link: VozKeyLink
    let pages: [PadPage]
    @Binding var status: String
    let add: (PadButton, PadPage.ID) -> Void
    @Environment(\.theme) private var theme
    @State private var expanded: Set<String> = []
    @State private var saving: ClientState.App?

    private var reporting: [VozKeyProtocol.Target] {
        link.targets.filter { link.clients[$0.id] != nil }
    }

    /// Apps already on a page as a switch button.
    private var saved: Set<String> {
        Set(pages.flatMap(\.buttons).compactMap {
            if case .host(let a) = $0.action, a.kind == .activateApp { a.argument } else { nil }
        })
    }

    var body: some View {
        List {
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
                    Text(target.label)
                }
                .themedRow()
            }
        }
        .contentMargins(.bottom, 56, for: .scrollContent)
        .themedScreen()
        .overlay {
            if reporting.isEmpty {
                ContentUnavailableView("Sin apps", systemImage: "macwindow",
                                       description: Text("Abre la app de VozKey en el Mac para ver aquí sus apps y ventanas"))
            }
        }
        .confirmationDialog("Guardar en", isPresented: Binding { saving != nil } set: { if !$0 { saving = nil } },
                            presenting: saving) { app in
            ForEach(pages) { page in
                Button(page.name) { add(PadStore.appButton(app), page.id) }
            }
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
                    if saved.contains(app.id) {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(theme.palette.tertiaryText)
                            .accessibilityLabel("Guardada")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !app.active && !app.windows.isEmpty {
                windowsToggle(app)
            }
        }
        .swipeActions(edge: .trailing) {
            Button("Guardar", systemImage: "pin") { saving = app }
                .tint(theme.palette.accent)
        }
        .contextMenu {
            ForEach(pages) { page in
                Button("Guardar en «\(page.name)»", systemImage: "pin") { add(PadStore.appButton(app), page.id) }
            }
        }
        .accessibilityIdentifier("app.\(app.name)")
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
        Button {
            send(slot, HostAction(kind: .focusWindow, argument: "\(app.id)\t\(index)\t\(title)"), title)
        } label: {
            Text(title.isEmpty ? "Ventana sin título" : title)
                .font(theme.fonts.caption)
                .foregroundStyle(title.isEmpty ? theme.palette.tertiaryText : theme.palette.secondaryText)
                .lineLimit(1)
                .padding(.leading, Monogram.size + 12) // under the app name
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
