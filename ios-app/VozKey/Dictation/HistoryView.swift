import SwiftUI

/// Past dictations and Comandos de voz, three lines each; a tap opens the entry with all its actions.
struct HistoryView: View {
    let link: any BoardLink
    let store: HistoryStore
    /// Runs a Comando de voz again, to the «dile a» target it had.
    let rerun: (VoiceCommand, UInt8?) async throws -> Void
    @State private var selected: UUID?

    var body: some View {
        List {
            ForEach(store.items) { entry in
                Button { selected = entry.id } label: { row(entry) }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button("Borrar", systemImage: "trash", role: .destructive) { store.delete(entry.id) }
                            .accessibilityIdentifier("historyDelete")
                    }
                    .accessibilityIdentifier("historyEntry")
            }
        }
        .overlay {
            if store.items.isEmpty { ContentUnavailableView("Sin mensajes", systemImage: "clock") }
        }
        .toolbar {
            Button("Vaciar", systemImage: "trash", role: .destructive) { store.clear() }
                .disabled(store.items.isEmpty)
        }
        .navigationTitle("Historial")
        .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let id = selected {
                HistoryDetailSheet(id: id, link: link, store: store, rerun: rerun)
            }
        }
    }

    /// At most three lines of text, then when, where and whether it was a command.
    private func row(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if entry.command != nil {
                    Image(systemName: "command").accessibilityIdentifier("historyCommand")
                }
                if entry.ayudante == true { Image(systemName: "sparkles").accessibilityLabel("VozKey") }
                Text(entry.text).lineLimit(3).truncationMode(.tail)
                    .accessibilityIdentifier("historyText")
            }
            HStack {
                Image(systemName: Self.icon(entry.state)).foregroundStyle(Self.color(entry.state))
                Text(entry.date, format: .dateTime.day().month().hour().minute())
                if let target = entry.target { Label(Self.targetTitle(target, link), systemImage: "arrow.right") }
                if let error = entry.error { Text(error).lineLimit(1) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    static func targetTitle(_ id: UInt8, _ link: any BoardLink) -> String {
        link.targets.first { $0.id == id }?.title ?? VozKeyProtocol.Target.title(id)
    }

    static func icon(_ s: HistoryEntry.State) -> String {
        switch s {
        case .pending: "clock"
        case .sent: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .copied: "doc.on.clipboard.fill"
        }
    }

    static func color(_ s: HistoryEntry.State) -> Color {
        switch s {
        case .pending: .secondary
        case .sent: .green
        case .failed: .orange
        case .copied: .blue
        }
    }
}
