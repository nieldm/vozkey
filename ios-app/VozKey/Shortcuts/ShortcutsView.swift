import SwiftUI

struct ShortcutsListView: View {
    @Bindable var store: ShortcutStore
    let targets: [VozKeyProtocol.Target]

    var body: some View {
        List {
            Section {
                ForEach($store.items) { $shortcut in
                    NavigationLink {
                        ShortcutEditor(shortcut: $shortcut, targets: targets)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(shortcut.phrase.isEmpty ? String(localized: "Sin frase") : shortcut.phrase)
                                if shortcut.isAppSpecific, let app = shortcut.app {
                                    Text("Solo en \(app)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(shortcut.summary).foregroundStyle(.secondary).monospaced().lineLimit(1)
                            if !shortcut.variants.isEmpty {
                                Image(systemName: "square.stack").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { store.items.remove(atOffsets: $0) }
            } footer: {
                Text("Di la frase al final de lo que dictas, por ejemplo «hola cerrar app». ⌘ es Cmd en el Mac y Super en Linux.")
            }
        }
        .navigationTitle("Atajos")
        .toolbar {
            Button {
                store.items.append(Shortcut(phrase: "", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("A"))))
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Nuevo atajo")
        }
    }
}
