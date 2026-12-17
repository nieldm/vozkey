import SwiftUI

/// The panel: swipeable pages of buttons that run actions on the targets, like a Stream Deck.
/// The first page lists the apps and windows open on the target, as its client reports them.
struct PadView: View {
    let link: VozKeyLink
    let focus: String?
    @Bindable var store: PadStore
    @Environment(\.theme) private var theme
    @State private var page: String = PadView.appsPage
    @State private var editing = false
    @State private var status = ""
    @State private var editingButton: ButtonRef?
    @State private var renaming = false
    @State private var newName = ""
    @State private var organizing = false

    static let appsPage = "apps"

    struct ButtonRef: Hashable { let page: PadPage.ID; let button: PadButton.ID }

    private var pageIndex: Int? { store.pages.firstIndex { $0.id.uuidString == page } }

    var body: some View {
        TabView(selection: $page) {
            OpenAppsPage(link: link, pages: store.pages, status: $status, add: add)
                .tag(Self.appsPage)
            ForEach($store.pages) { $p in
                PadGrid(link: link, focus: focus, page: $p, editing: editing, status: $status) { id in
                    editingButton = ButtonRef(page: p.id, button: id)
                }
                .tag(p.id.uuidString)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .safeAreaInset(edge: .bottom) {
            if !status.isEmpty {
                Text(status)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .padding(.bottom, 36)
                    .accessibilityIdentifier("padStatus")
            }
        }
        .themedScreen()
        .navigationTitle(pageIndex.map { store.pages[$0].name } ?? "Apps abiertas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if pageIndex != nil {
                Button(editing ? "Hecho" : "Editar") { editing.toggle() }
                    .accessibilityIdentifier("padEdit")
            }
            Menu {
                Button("Nueva página", systemImage: "plus.rectangle.on.rectangle") {
                    let new = PadPage(name: "Página \(store.pages.count + 1)", buttons: [])
                    store.pages.append(new)
                    page = new.id.uuidString
                    editing = true
                }
                Button("Organizar páginas", systemImage: "list.bullet") { organizing = true }
                    .accessibilityIdentifier("padOrganize")
                if let i = pageIndex {
                    Button("Renombrar página", systemImage: "pencil") {
                        newName = store.pages[i].name
                        renaming = true
                    }
                    Button("Borrar página", systemImage: "trash", role: .destructive) {
                        store.pages.remove(at: i)
                        page = Self.appsPage
                    }
                    .disabled(store.pages.count == 1)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityIdentifier("padMenu")
        }
        .sheet(isPresented: $organizing) {
            PagesOrganizer(pages: $store.pages)
        }
        .alert("Nombre de la página", isPresented: $renaming) {
            TextField("Nombre", text: $newName)
            Button("Guardar") { if let i = pageIndex, !newName.isEmpty { store.pages[i].name = newName } }
            Button("Cancelar", role: .cancel) {}
        }
        .navigationDestination(item: $editingButton) { ref in
            if let p = store.pages.firstIndex(where: { $0.id == ref.page }),
               let b = store.pages[p].buttons.firstIndex(where: { $0.id == ref.button }) {
                PadButtonEditor(button: $store.pages[p].buttons[b]) {
                    store.pages[p].buttons.remove(at: b)
                    editingButton = nil
                }
            }
        }
        .onAppear {
            // A desktop client answers with its open apps and windows.
            Task { try? await link.send(command: VozKeyProtocol.hostAction(target: VozKeyProtocol.broadcastTarget,
                                                                          HostAction(kind: .refresh))) }
        }
    }

    private func add(_ button: PadButton, to pageID: PadPage.ID) {
        guard let i = store.pages.firstIndex(where: { $0.id == pageID }) else { return }
        store.pages[i].buttons.append(button)
        status = "«\(button.title)» añadido a \(store.pages[i].name)"
    }
}

/// One page of buttons.
private struct PadGrid: View {
    let link: VozKeyLink
    let focus: String?
    @Binding var page: PadPage
    let editing: Bool
    @Binding var status: String
    let edit: (PadButton.ID) -> Void
    @Environment(\.theme) private var theme

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 12)]

    var body: some View {
        ScrollView {
            if let focus {
                Label("En foco: \(focus)", systemImage: "macwindow")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(editing ? page.buttons : PadStore.visible(page.buttons, focus: focus)) { button in
                    Button {
                        if editing { edit(button.id) } else { run(button) }
                    } label: {
                        PadTile(title: button.title, symbol: button.symbol,
                                subtitle: button.isAppSpecific ? button.app : nil)
                    }
                    .buttonStyle(.plain)
                    .disabled(!editing && link.state != .ready)
                    .modifier(Reorderable(editing: editing, id: button.id) { moved in
                        guard let from = page.buttons.firstIndex(where: { $0.id == moved }),
                              let to = page.buttons.firstIndex(where: { $0.id == button.id }), from != to else { return }
                        withAnimation(.snappy) {
                            page.buttons.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
                        }
                    })
                    .accessibilityIdentifier("pad.\(button.title)")
                }
                if editing {
                    Button {
                        let new = PadButton(title: "Nuevo", symbol: "square",
                                            action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))]))
                        page.buttons.append(new)
                        edit(new.id)
                    } label: {
                        PadTile(title: "Añadir", symbol: "plus", subtitle: nil, dashed: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("padAdd")
                }
            }
            .padding(.bottom, 40)
        }
        .padding(.horizontal)
        .overlay {
            if page.buttons.isEmpty && !editing {
                ContentUnavailableView("Página vacía", systemImage: "square.grid.2x2",
                                       description: Text("Pulsa Editar para añadir botones, o guarda apps desde Apps abiertas."))
            }
        }
    }

    private func run(_ button: PadButton) {
        Task {
            do {
                try await PadRunner.run(button, link: link)
                status = button.title
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

/// In edit mode a tile can be dragged onto another to take its place.
private struct Reorderable: ViewModifier {
    let editing: Bool
    let id: PadButton.ID
    let move: (PadButton.ID) -> Void

    func body(content: Content) -> some View {
        if editing {
            content
                .draggable(id.uuidString)
                .dropDestination(for: String.self) { items, _ in
                    guard let first = items.first, let moved = UUID(uuidString: first) else { return false }
                    move(moved)
                    return true
                }
        } else {
            content
        }
    }
}

/// Order, rename and delete pages.
private struct PagesOrganizer: View {
    @Binding var pages: [PadPage]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("Apps abiertas", systemImage: "macwindow")
                        .foregroundStyle(.secondary)
                } footer: {
                    Text("Siempre es la primera página")
                }
                Section {
                    ForEach($pages) { $page in
                        TextField("Nombre", text: $page.name)
                    }
                    .onMove { pages.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { offsets in
                        if pages.count > offsets.count { pages.remove(atOffsets: offsets) }
                    }
                } header: {
                    Text("Tus páginas")
                } footer: {
                    Text("Arrastra para cambiar el orden en que aparecen al deslizar")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Organizar páginas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Hecho") { dismiss() }.accessibilityIdentifier("organizeDone")
            }
        }
    }
}

struct PadTile: View {
    let title: String
    let symbol: String
    let subtitle: String?
    var dashed = false
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.radius == 0 ? 0 : 16)
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title)
                .frame(height: 34)
            Text(title)
                .font(theme.fonts.label)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if let subtitle {
                Text(subtitle).font(theme.fonts.caption).foregroundStyle(theme.palette.secondaryText).lineLimit(1)
            }
        }
        .foregroundStyle(theme.palette.text)
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 100)
        .background(shape.fill(dashed ? Color.clear : theme.palette.surface))
        .overlay {
            if dashed {
                shape.stroke(theme.palette.secondaryText, style: StrokeStyle(lineWidth: 1.5, dash: [5]))
            } else {
                shape.stroke(theme.palette.border, lineWidth: theme.borderWidth)
            }
        }
        .contentShape(shape)
    }
}

/// Apps and windows open on each target that has a client. The app in front comes first with
/// its windows; the rest are alphabetical with their windows folded. Swipe an app to save it.
private struct OpenAppsPage: View {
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
                try await link.send(command: VozKeyProtocol.hostAction(target: slot, action))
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

struct PadButtonEditor: View {
    @Binding var button: PadButton
    let delete: () -> Void

    private static let symbols = [
        "square", "return", "keyboard", "command", "rectangle.on.rectangle", "camera.viewfinder",
        "app", "terminal", "gamecontroller", "headphones", "speaker.wave.2", "speaker.plus",
        "speaker.minus", "speaker.slash", "playpause", "forward", "backward", "mic", "bubble.left",
        "link", "moon", "lock", "bolt", "star",
    ]

    private var isHost: Binding<Bool> {
        Binding {
            if case .host = button.action { true } else { false }
        } set: { host in
            button.action = host
                ? .host(HostAction(kind: .openApp))
                : .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))])
        }
    }

    var body: some View {
        Form {
            Section("Botón") {
                TextField("Nombre", text: $button.title)
                    .accessibilityIdentifier("padTitle")
                Picker("Icono", selection: $button.symbol) {
                    ForEach(Self.symbols, id: \.self) { Label($0, systemImage: $0).labelStyle(.iconOnly).tag($0) }
                }
                .pickerStyle(.navigationLink)
            }
            Section {
                Picker("Hace", selection: isHost) {
                    Text("Teclas").tag(false)
                    Text("Acción en el equipo").tag(true)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(isHost.wrappedValue
                     ? "La ejecuta la app de VozKey en el Mac o el plugin de la Deck."
                     : "La placa las pulsa como teclado. Funciona en cualquier destino.")
            }
            switch button.action {
            case .keys:
                StepsSection(title: "Teclas", steps: Binding {
                    if case .keys(let s) = button.action { s } else { [] }
                } set: { button.action = .keys($0) }, allowsDictatedText: false)
            case .host(let action):
                hostSection(action)
            }
            Section {
                TextField("Todas las apps", text: Binding(
                    get: { button.app ?? "" },
                    set: { button.app = $0.isEmpty ? nil : $0 }
                ))
                .autocorrectionDisabled()
                if let app = FocusProfiles.shared.current, !button.isAppSpecific {
                    Button("Usar «\(app)»") { button.app = app }
                }
            } header: {
                Text("Solo con la app en foco")
            } footer: {
                Text("Vacío: el botón sale siempre. Con una app, solo sale cuando está en foco.")
            }
            Section {
                Button("Borrar botón", role: .destructive, action: delete)
            }
        }
        .navigationTitle(button.title.isEmpty ? "Botón" : button.title)
    }

    @ViewBuilder
    private func hostSection(_ action: HostAction) -> some View {
        let binding = Binding<HostAction> {
            if case .host(let a) = button.action { a } else { action }
        } set: { button.action = .host($0) }
        Section("Acción") {
            Picker("Acción", selection: binding.kind) {
                ForEach(HostAction.Kind.editable + (HostAction.Kind.editable.contains(action.kind) ? [] : [action.kind]), id: \.self) { Label($0.name, systemImage: $0.symbol).tag($0) }
            }
            if let arg = action.kind.argument {
                TextField(arg.example, text: binding.argument)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel(arg.label)
            }
        }
    }
}
