import SwiftUI

/// The phrases of one spoken command, a list per grammar: those of a built-in command in Comandos
/// de voz, and those of a plugin's command in Ajustes > Plugins.
struct PhrasesEditor: View {
    let title: String
    var detail: String?
    let grammars: [CommandLexicon.Grammar]
    let phrases: (CommandLexicon.Grammar) -> Binding<[String]>
    let defaults: (CommandLexicon.Grammar) -> [String]
    /// Phrases of it that will not be heard, read again as the user types.
    var warnings: () -> [String] = { [] }

    var body: some View {
        Form {
            let unheard = warnings()
            if !unheard.isEmpty {
                Section("Frases que no se oirán") {
                    ForEach(unheard, id: \.self) { Label($0, systemImage: "exclamationmark.triangle") }
                }
            }
            ForEach(grammars, id: \.self) { grammar in
                list(grammar)
            }
            if grammars.contains(where: { phrases($0).wrappedValue != defaults($0) }) {
                Section {
                    Button("Volver a las originales", systemImage: "arrow.counterclockwise") {
                        for grammar in grammars { phrases(grammar).wrappedValue = defaults(grammar) }
                    }
                }
            }
        }
        .navigationTitle(title)
    }

    private func list(_ grammar: CommandLexicon.Grammar) -> some View {
        let phrases = phrases(grammar)
        return Section {
            ForEach(phrases.wrappedValue.indices, id: \.self) { i in
                TextField("frase", text: phrases[i])
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("phrase-\(grammar == .english ? "en" : "es")-\(i)")
            }
            .onDelete { phrases.wrappedValue.remove(atOffsets: $0) }
            Button("Añadir frase", systemImage: "plus") { phrases.wrappedValue.append("") }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                if grammar == grammars.first, let detail { Text(detail) }
                if grammars.count > 1 { Text(grammar == .english ? "Inglés" : "Español").bold() }
            }
        } footer: {
            if grammar == grammars.last {
                Text("Da igual las mayúsculas, los acentos y la puntuación. Añade variantes por si el dictado lo escribe distinto.")
            }
        }
    }
}
