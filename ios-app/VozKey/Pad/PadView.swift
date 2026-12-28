import SwiftUI

/// The panel: swipeable pages of buttons that run actions on the targets, like a Stream Deck.
/// It opens on the first page of buttons; swiping right from there shows the apps and windows
/// open on the target, as its client reports them.
struct PadView: View {
    let link: any BoardLink
    @Bindable var store: PadStore
    let runner: CommandRunner
    @Environment(\.theme) private var theme
    @State private var page: String
    @State private var editing = false
    @State private var status = ""
    @State private var editingButton: ButtonRef?
    @State private var renaming = false
    @State private var newName = ""
    @State private var organizing = false

    static let appsPage = "apps"

    init(link: any BoardLink, store: PadStore, runner: CommandRunner) {
        self.link = link
        self.store = store
        self.runner = runner
        _page = State(initialValue: store.pages.first?.id.uuidString ?? Self.appsPage)
    }

    struct ButtonRef: Hashable { let page: PadPage.ID; let button: PadButton.ID }

    private var pageIndex: Int? { store.pages.firstIndex { $0.id.uuidString == page } }

    var body: some View {
        TabView(selection: $page) {
            OpenAppsView(link: link, pages: store.pages, status: $status, add: add)
                .tag(Self.appsPage)
            ForEach($store.pages) { $p in
                PadGrid(link: link, runner: runner, page: $p, editing: editing, status: $status) { id in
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
        .navigationTitle(pageIndex.map { store.pages[$0].name } ?? String(localized: "Apps abiertas"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if pageIndex != nil {
                Button(editing ? "Hecho" : "Editar") { editing.toggle() }
                    .accessibilityIdentifier("padEdit")
            }
            Menu {
                Button("Nueva página", systemImage: "plus.rectangle.on.rectangle") {
                    let new = PadPage(name: String(localized: "Página \(store.pages.count + 1)"), buttons: [])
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
            if let current = store.button(page: ref.page, id: ref.button) {
                PadButtonEditor(button: Binding {
                    store.button(page: ref.page, id: ref.button) ?? current
                } set: {
                    store.set($0, page: ref.page, id: ref.button)
                }) {
                    store.set(nil, page: ref.page, id: ref.button)
                    editingButton = nil
                }
            }
        }
    }

    private func add(_ button: PadButton, to pageID: PadPage.ID) {
        guard let i = store.pages.firstIndex(where: { $0.id == pageID }) else { return }
        store.pages[i].buttons.append(button)
        status = String(localized: "«\(button.title)» añadido a \(store.pages[i].name)")
    }
}

/// One page of buttons.
private struct PadGrid: View {
    let link: any BoardLink
    let runner: CommandRunner
    @Binding var page: PadPage
    let editing: Bool
    @Binding var status: String
    let edit: (PadButton.ID) -> Void
    @Environment(\.theme) private var theme

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 12)]

    /// Read live: the panel stays open while the app in front changes.
    private var focus: String? { link.activeFocus }

    /// Without a board only a plugin's buttons work, so only they show; editing shows them all.
    private var shown: [PadButton] {
        if editing { return page.buttons }
        let visible = PadStore.visible(page.buttons, focus: focus)
        return link.hasBoard ? visible : visible.filter { $0.plugin != nil }
    }

    var body: some View {
        ScrollView {
            if let focus {
                Label("En foco: \(focus)", systemImage: "macwindow")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !editing, !link.hasBoard, !shown.isEmpty {
                Label("Sin placa: solo se muestran los botones de plugins.", systemImage: "cable.connector.slash")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(shown) { button in
                    let noSlot = button.isMando && link.mandoSlot == nil
                    let pluginOff = button.pluginIsOff()
                    Button {
                        if editing { edit(button.id) } else if !button.isMando && !pluginOff { run(button) }
                    } label: {
                        PadTile(title: button.title, symbol: button.symbol,
                                subtitle: !editing && noSlot ? "Elige un ordenador" : button.isAppSpecific ? button.app : nil)
                    }
                    .buttonStyle(PadButtonStyle(button: editing ? nil : button, link: link))
                    .disabled(!editing && noSlot)
                    .opacity(!editing && pluginOff ? 0.4 : 1)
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
                        let new = PadButton(title: String(localized: "Nuevo"), symbol: "square",
                                            action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))]))
                        page.buttons.append(new)
                        edit(new.id)
                    } label: {
                        PadTile(title: String(localized: "Añadir"), symbol: "plus", subtitle: nil, dashed: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("padAdd")
                }
            }
            .padding(.bottom, 40)
        }
        .systemMargins()
        .overlay {
            if page.buttons.isEmpty && !editing {
                ContentUnavailableView("Página vacía", systemImage: "square.grid.2x2",
                                       description: Text("Pulsa Editar para añadir botones, o guarda apps desde Apps abiertas."))
            } else if shown.isEmpty && !editing && !link.hasBoard {
                ContentUnavailableView("Sin placa", systemImage: "cable.connector.slash",
                                       description: Text("""
                                           Estos botones actúan en un Ordenador a través de la placa VozKey. \
                                           Enciéndela y la app se conecta sola; mientras, puedes editarlos.
                                           """))
                    .accessibilityIdentifier("padNoBoard")
            }
        }
    }

    private func run(_ button: PadButton) {
        Task {
            do {
                if let app = PadRunner.appToSwitch(button, focus: link.activeFocus) {
                    let target = link.status?.activeTarget ?? VozKeyProtocol.broadcastTarget
                    guard try await PadRunner.bringForward(app, target: target, link: link, focus: { link.activeFocus }) else {
                        status = String(localized: "«\(app)» no está abierta")
                        return
                    }
                }
                try await PadRunner.run(button, link: link, runner: runner)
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
            PadIcon(symbol)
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
