import SwiftUI

/// The Registro: every write the Placa simulada received, newest first, with its time, the gap
/// since the one before, where it landed and what it said. Tapping a row shows its bytes.
struct SimulatedBoardView: View {
    let link: any BoardLink
    @State private var expanded: Set<Int> = []
    @Environment(\.theme) private var theme

    private var log: [SimulatedBoard.Entry] { link.simulator?.log ?? [] }

    var body: some View {
        List {
            if log.isEmpty {
                ContentUnavailableView("Sin mensajes", systemImage: "list.bullet.rectangle",
                                       description: Text("Dicta o usa el Panel: aquí sale lo que recibiría la placa"))
            }
            ForEach(log.reversed()) { entry in
                row(entry)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if expanded.remove(entry.id) == nil { expanded.insert(entry.id) }
                    }
            }
            .themedRow()
        }
        .themedScreen()
        .navigationTitle("Registro")
        .accessibilityIdentifier("boardLog")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let text = link.simulator?.transcript, !text.isEmpty {
                    ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Compartir registro")
                }
                Button("Borrar", systemImage: "trash") { link.clearSimulatorLog() }
                    .disabled(log.isEmpty)
            }
        }
    }

    private func row(_ entry: SimulatedBoard.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.kind).font(theme.fonts.body.bold())
                Spacer()
                Text(gap(entry)).foregroundStyle(theme.palette.secondaryText)
                Text(SimulatedBoard.time(entry.date)).foregroundStyle(theme.palette.secondaryText)
            }
            .font(theme.fonts.caption.monospacedDigit())
            Text(entry.summary).font(theme.fonts.body)
            Text("Destino activo: \(targetName(entry.active))")
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
            if expanded.contains(entry.id), let simulator = link.simulator {
                ForEach(Array(entry.writes.enumerated()), id: \.offset) { _, write in
                    Text(simulator.hex(write)).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }
    }

    /// "Mac", "Hueco 4", "USB" or "Todos".
    private func targetName(_ id: UInt8) -> String {
        link.simulator?.targets.first { $0.id == id }?.title ?? VozKeyProtocol.Target.title(id)
    }

    /// "+120 ms" since the write before, empty for the first.
    private func gap(_ entry: SimulatedBoard.Entry) -> String {
        guard entry.id > 0, entry.id - 1 < log.count else { return "" }
        let ms = Int(entry.date.timeIntervalSince(log[entry.id - 1].date) * 1000)
        return "+\(ms) ms"
    }
}
