import SwiftUI

/// «Mac por la red»: pair with a Mac that shows a code, see whether it is connected, forget it.
struct NetworkMacView: View {
    let mac: NetworkMac
    @State private var chosen: NetworkMac.Found?
    @State private var code = ""
    @State private var pairing = false
    @State private var error: String?
    @Environment(\.theme) private var theme

    var body: some View {
        List {
            if let paired = mac.paired {
                pairedSection(paired)
            } else {
                findSection
            }
            if let error {
                Text(error)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.recording)
                    .accessibilityIdentifier("networkMacError")
                    .themedRow()
            }
        }
        .themedScreen()
        .navigationTitle("Mac por la red")
        .onAppear { mac.look(true) }
        .onDisappear { mac.look(false) }
        .alert("Código del Mac", isPresented: Binding { chosen != nil } set: { if !$0 { chosen = nil } }) {
            TextField("000000", text: $code)
                .keyboardType(.numberPad)
                .accessibilityIdentifier("networkMacCode")
            Button("Emparejar") { if let chosen { pair(chosen) } }
            Button("Cancelar", role: .cancel) { chosen = nil }
        } message: {
            Text("Escribe el código que muestra \(chosen?.name ?? String(localized: "el Mac")).")
        }
    }

    private func pairedSection(_ paired: NetworkMac.Paired) -> some View {
        Section {
            LabeledContent("Mac", value: paired.name)
            LabeledContent("Estado", value: stateText)
                .accessibilityIdentifier("networkMacState")
            Button("Olvidar este Mac", role: .destructive) {
                error = nil
                mac.forget()
            }
            .accessibilityIdentifier("networkMacForget")
        } footer: {
            Text(mac.state == .rejected
                 ? String(localized: "El Mac ya no reconoce este iPhone. Olvídalo aquí y vuelve a emparejarlo.")
                 : String(localized: "Sin placa, lo que dictes se teclea en este Mac, y ves sus apps abiertas. Con la placa conectada, todo va a la placa."))
        }
        .themedRow()
    }

    private var findSection: some View {
        Section {
            let shown = mac.found.filter(\.pairing)
            if shown.isEmpty {
                Label("Buscando Macs…", systemImage: "wifi")
                    .foregroundStyle(theme.palette.secondaryText)
                    .accessibilityIdentifier("networkMacSearching")
            }
            ForEach(shown) { found in
                Button {
                    code = ""
                    error = nil
                    chosen = found
                } label: {
                    HStack {
                        Label(found.name, systemImage: "laptopcomputer")
                        Spacer()
                        if pairing { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(pairing)
                .accessibilityIdentifier("networkMac-\(found.id)")
            }
        } header: {
            Text("Emparejar un Mac")
        } footer: {
            Text("En el Mac, abre VozKey y pulsa «Emparejar iPhone»: aparece aquí y muestra un código. El iPhone y el Mac tienen que estar en la misma wifi.")
        }
        .themedRow()
    }

    private var stateText: String {
        switch mac.state {
        case .unpaired: ""
        case .searching: String(localized: "Buscando en la wifi…")
        case .connecting: String(localized: "Conectando…")
        case .connected: String(localized: "Conectado")
        case .rejected: String(localized: "Rechazado")
        }
    }

    private func pair(_ found: NetworkMac.Found) {
        let typed = code.filter(\.isNumber)
        chosen = nil
        pairing = true
        Task {
            do {
                try await mac.pair(found, code: typed, phoneName: UIDevice.current.name)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
            pairing = false
        }
    }
}
