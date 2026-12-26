import Foundation

/// A Herramienta: something the app does that the Ayudante's model may call, with text arguments.
/// The names and descriptions are for the model, in English; `step` is what the user sees.
struct AppTool {
    struct Parameter: Hashable, Sendable {
        let name: String
        let description: String
        var required = true
        /// The only values it takes, when they are few.
        var choices: [String] = []
    }

    typealias Arguments = [String: String]

    let name: String
    let description: String
    var parameters: [Parameter] = []
    /// SF Symbol of the step.
    var symbol = "sparkles"
    /// It changes something, so it goes to the Historial. Looking does not.
    var acts = true
    /// Asked before it runs: what is hard to undo.
    var needsConfirmation: (Arguments) -> Bool = { _ in false }
    /// What it does, in the user's language: «Abrir Safari en Mac».
    let step: (Arguments) -> String
    /// Returns what the model reads. `AppToolMistake` goes back to the model; any other error ends the request.
    let run: (Arguments) async throws -> String

    /// A long text cut for a step.
    static func short(_ text: String) -> String { text.count > 60 ? text.prefix(60) + "…" : text }
}

/// The model asked for something that does not exist («Mak»): nothing ran, and it may try again.
struct AppToolMistake: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

/// A plugin with Herramientas of its own, beyond its Comandos de voz.
protocol OffersTools: VozKeyPlugin {
    /// Made anew for each request, so a limit counts per request.
    func tools() -> [AppTool]
}
