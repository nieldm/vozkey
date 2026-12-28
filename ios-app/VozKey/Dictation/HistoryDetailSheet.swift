import SwiftUI
import UIKit

/// One Historial entry in full, with every action for it: send it again (here or to another
/// target), copy, correct, repeat the command, share and delete.
struct HistoryDetailSheet: View {
    let id: UUID
    let link: any BoardLink
    let store: HistoryStore
    let rerun: (VoiceCommand, UInt8?) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var actions = HistoryActions()
    @State private var copied = false
    @State private var copiedCleared = false
    @State private var correcting = false

    private var entry: HistoryEntry? { store.items.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            Group {
                if let entry { form(entry) } else { ContentUnavailableView("Borrado", systemImage: "trash") }
            }
            .navigationTitle(entry?.command == nil ? "Dictado" : "Comando")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { dismiss() }.accessibilityIdentifier("historyDetailClose")
                }
            }
        }
        .sheet(isPresented: $correcting) { CorrectionSheet(text: entry?.text ?? "") }
    }

    private func form(_ entry: HistoryEntry) -> some View {
        Form {
            Section {
                Text(entry.text).textSelection(.enabled).accessibilityIdentifier("historyDetailText")
                LabeledContent("Hora") { Text(entry.date, format: .dateTime.day().month().year().hour().minute()) }
                LabeledContent("Tipo", value: entry.ayudante == true ? "VozKey"
                    : entry.command == nil ? String(localized: "Dictado") : String(localized: "Comando"))
                    .accessibilityIdentifier("historyDetailKind")
                LabeledContent("Destino", value: entry.target.map { HistoryView.targetTitle($0, link) }
                    ?? String(localized: "El activo"))
                if let error = entry.error { LabeledContent("Error", value: error) }
            }
            if let cleared = entry.cleared { clearedSection(cleared) }
            // A step of the Ayudante is a description, not a text to type.
            if entry.ayudante != true { Section { sendActions(entry) } }
            Section {
                Button(copied ? "Copiado" : "Copiar", systemImage: copied ? "checkmark" : "doc.on.doc") { copy(entry) }
                    .accessibilityIdentifier("historyCopy")
                if entry.command == nil, entry.ayudante != true {
                    Button("Corregir", systemImage: "character.cursor.ibeam") { correcting = true }
                        .accessibilityIdentifier("historyCorrect")
                }
                ShareLink(item: entry.text) { Label("Compartir", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("historyShare")
                Button("Borrar", systemImage: "trash", role: .destructive) {
                    store.delete(entry.id)
                    dismiss()
                }
                .accessibilityIdentifier("historyDetailDelete")
                .disabled(actions.isBusy)
            }
        }
    }

    /// What a «VozKey borrar» discarded, to get it back.
    private func clearedSection(_ cleared: String) -> some View {
        Section("Texto borrado") {
            Text(cleared).textSelection(.enabled).accessibilityIdentifier("historyClearedText")
            actionButton(.resend, String(localized: "Volver a enviar"), "paperplane", id: "historyResendCleared") {
                try await link.send(text: cleared)
            }
            Button(copiedCleared ? "Copiado" : "Copiar", systemImage: copiedCleared ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = cleared
                copiedCleared = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copiedCleared = false
                }
            }
            .accessibilityIdentifier("historyCopyCleared")
        }
    }

    @ViewBuilder
    private func sendActions(_ entry: HistoryEntry) -> some View {
        if let command = entry.command {
            if command.canRepeat {
                actionButton(.repeatCommand, String(localized: "Repetir el comando"), "arrow.clockwise", id: "historyRepeat") {
                    try await rerun(command, entry.target)
                }
            } else {
                Text("Este comando no se puede repetir.").foregroundStyle(.secondary)
            }
        } else {
            actionButton(.resend, String(localized: "Volver a enviar"), "paperplane", id: "historyResend") {
                try await link.send(text: entry.text)
                store.mark(entry.id, sent: true)
            }
        }
        if entry.command?.canRepeat ?? true {
            ForEach(link.targets.filter(\.paired)) { target in
                actionButton(.sendTo(target.id), String(localized: "Enviar a \(target.title)"), "arrow.right", id: "historySendTo-\(target.id)") {
                    if let command = entry.command {
                        try await rerun(command, target.id)
                    } else {
                        try await HistoryActions.send(entry.text, to: target.id, active: link.status?.activeTarget, on: link)
                        store.mark(entry.id, sent: true)
                    }
                }
            }
        }
    }

    private func actionButton(_ action: HistoryActions.Action, _ title: String, _ icon: String, id: String,
                              _ work: @escaping () async throws -> Void) -> some View {
        Button {
            Task { await actions.run(action, work) }
        } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                switch actions.phase(action) {
                case .running: ProgressView()
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed(let reason):
                    Text(reason).font(.caption).foregroundStyle(.orange).lineLimit(2)
                        .accessibilityIdentifier("\(id)Error")
                case nil: EmptyView()
                }
            }
        }
        .disabled(actions.isBusy)
        .accessibilityIdentifier(id)
    }

    private func copy(_ entry: HistoryEntry) {
        UIPasteboard.general.string = entry.text
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}
