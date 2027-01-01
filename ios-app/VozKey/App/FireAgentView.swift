import SwiftUI

/// «Despedir» asks first, since nothing comes back: a live Agente's terminal ends on its machine and its chat is
/// deleted. If hc could not end it, an alert says so and everything stays.
struct FireAgentConfirmation: ViewModifier {
    let hc: HcPlugin?
    /// The Agente to fire, set by the «Despedir» button; nil when no question is open.
    @Binding var entry: AgentChatList.Entry?
    /// Fired: the chat open on it closes.
    var fired: () -> Void = {}
    @State private var failed: String?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(title, isPresented: asking, titleVisibility: .visible, presenting: entry) { entry in
                Button("Despedir", role: .destructive) {
                    Task {
                        guard let hc else { return }
                        if await hc.fire(entry) { fired() } else { failed = entry.name }
                    }
                }
                .accessibilityIdentifier("fireConfirm")
            } message: { entry in
                Text(entry.terminal != nil ? "Se cierra su terminal y se borra la conversación."
                                           : "Se borra la conversación y ya no se podrá retomar.")
            }
            .alert(Text("No se pudo despedir a \(failed ?? "")"), isPresented: failing) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Comprueba la conexión con el Mac y vuelve a probar.")
            }
    }

    private var title: Text { Text("¿Despedir a \(entry?.name ?? "")?") }
    private var asking: Binding<Bool> { Binding { entry != nil } set: { if !$0 { entry = nil } } }
    private var failing: Binding<Bool> { Binding { failed != nil } set: { if !$0 { failed = nil } } }
}

extension View {
    func firesAgent(_ hc: HcPlugin?, entry: Binding<AgentChatList.Entry?>, fired: @escaping () -> Void = {}) -> some View {
        modifier(FireAgentConfirmation(hc: hc, entry: entry, fired: fired))
    }
}
