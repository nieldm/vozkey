import SwiftUI

/// Tap a misheard word in what was sent and type how it should be written. The fix is saved as
/// an abbreviation (heard word → right word), so it applies to every later dictation, and the
/// right word joins the vocabulary the post-processor uses.
struct CorrectionSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    @State private var heard: String?
    @State private var fixed = ""

    private var words: [String] {
        text.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Toca la palabra mal escrita") {
                    FlowLayout(spacing: 8) {
                        ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                            Button(word) {
                                heard = word
                                fixed = ""
                            }
                            .buttonStyle(.bordered)
                            .tint(heard == word ? .accentColor : .secondary)
                        }
                    }
                }
                if let heard {
                    Section {
                        TextField("Cómo debería ser", text: $fixed)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onSubmit(save)
                    } header: {
                        Text("«\(heard)» debería ser")
                    } footer: {
                        Text("A partir de ahora «\(heard)» se escribirá así en cualquier dictado. Lo puedes editar en Abreviaturas.")
                    }
                }
            }
            .navigationTitle("Corregir")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled(heard == nil || fixed.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        guard let heard else { return }
        let right = fixed.trimmingCharacters(in: .whitespaces)
        guard !right.isEmpty else { return }
        Correction.save(heard: heard, as: right, abbreviations: AbbreviationStore.shared, postProcessor: PostProcessor.shared)
        dismiss()
    }
}

enum Correction {
    /// Adds `heard` as another way of saying `right` (one entry per right word), and `right`
    /// to the vocabulary.
    static func save(heard: String, as right: String, abbreviations: AbbreviationStore, postProcessor: PostProcessor) {
        let key = heard.lowercased()
        if let i = abbreviations.items.firstIndex(where: { $0.text == right }) {
            if !abbreviations.items[i].phrases.contains(where: { $0.lowercased() == key }) {
                abbreviations.items[i].phrases.append(key)
            }
        } else {
            abbreviations.items.append(Abbreviation(phrases: [key], text: right))
        }
        if !postProcessor.vocabulary.contains(right) {
            postProcessor.vocabulary.append(right)
        }
    }
}

/// Lays children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows.removeLast()
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
            rows.append(row)
        }
        return rows
    }
}
