import SwiftUI
import UIKit

/// Past dictations: copy one, or send it again to the active target.
struct HistoryView: View {
    let link: VozKeyLink
    let store: HistoryStore
    @State private var status = ""

    var body: some View {
        List {
            if !status.isEmpty {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(store.items) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.text).textSelection(.enabled)
                    HStack {
                        Image(systemName: icon(entry.state)).foregroundStyle(color(entry.state))
                        Text(entry.date, format: .dateTime.day().month().hour().minute())
                        if let error = entry.error { Text(error).lineLimit(1) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .swipeActions(edge: .leading) {
                    Button("Copiar", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text }
                        .tint(.blue)
                    Button("Reenviar", systemImage: "paperplane") { resend(entry) }
                        .tint(.green)
                }
                .swipeActions(edge: .trailing) {
                    Button("Borrar", systemImage: "trash", role: .destructive) { store.delete(entry.id) }
                }
                .contextMenu {
                    Button("Copiar", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text }
                    Button("Reenviar", systemImage: "paperplane") { resend(entry) }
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
    }

    private func resend(_ entry: HistoryEntry) {
        Task {
            do {
                status = String(localized: "Enviando…")
                try await link.send(text: entry.text)
                store.mark(entry.id, sent: true)
                status = String(localized: "Enviado")
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func icon(_ s: HistoryEntry.State) -> String {
        switch s {
        case .pending: "clock"
        case .sent: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private func color(_ s: HistoryEntry.State) -> Color {
        switch s {
        case .pending: .secondary
        case .sent: .green
        case .failed: .orange
        }
    }
}
