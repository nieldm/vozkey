import Foundation
import LocalAuthentication

/// Asks the owner of the iPhone to confirm, with Face ID or the passcode.
protocol Authenticator {
    /// False when the person cancels or fails.
    func authenticate(reason: String) async -> Bool
}

struct DeviceOwnerAuthenticator: Authenticator {
    func authenticate(reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

/// Types a Credencial on the active Ordenador. Only the Llavero screen calls it: no Comando de voz,
/// Ayudante, Agente or plugin reaches it. Nothing it types goes to the Historial or to a log.
final class CredentialRunner {
    enum Failure: LocalizedError, Equatable {
        case notConnected, broadcast, denied, moved

        var errorDescription: String? {
            switch self {
            case .notConnected: String(localized: "VozKey no está conectado")
            case .broadcast: String(localized: "Elige un solo Ordenador: una Credencial no se manda a todos")
            case .denied: String(localized: "No se confirmó la identidad")
            case .moved: String(localized: "El Ordenador activo cambió: no se mandó nada")
            }
        }
    }

    private let runner: CommandRunner
    private let store: CredentialStore
    private let authenticator: any Authenticator

    init(runner: CommandRunner, store: CredentialStore = .shared, authenticator: any Authenticator = DeviceOwnerAuthenticator()) {
        self.runner = runner
        self.store = store
        self.authenticator = authenticator
    }

    /// A board to type on: without one, the Llavero only keeps the Credenciales.
    var hasBoard: Bool { runner.link.hasBoard }

    /// The active Ordenador's name, nil when there is none to type on.
    var destination: String? {
        let (active, targets) = runner.current()
        guard let active else { return nil }
        return targets.first { $0.id == active }?.title ?? VozKeyProtocol.Target.title(active)
    }

    /// Asks for Face ID naming the destination, then types `part` there. In chat mode the board would
    /// press Enter before and after the text, which submits a login form empty, so chat mode is off
    /// while it types and back on after, also when the send fails. The board reads chat mode when it
    /// starts typing, not when the text arrives, so chat mode comes back only once the text is typed.
    func send(_ credential: Credential, _ part: CredentialPart) async throws {
        let (active, targets) = runner.current()
        guard let active, let destination else { throw Failure.notConnected }
        guard active != VozKeyProtocol.broadcastTarget else { throw Failure.broadcast }
        guard await authenticator.authenticate(reason: String(localized: "Mandar a \(destination)")) else { throw Failure.denied }
        // Face ID named this Ordenador: if another became active meanwhile, nothing goes anywhere.
        guard runner.current().active == active else { throw Failure.moved }
        let text = part.keystrokes(username: credential.username, password: try store.password(of: credential.id),
                                   pressEnter: credential.pressEnter)
        let chat = targets.first { $0.id == active }?.chat ?? false
        let link = runner.link
        try await runner.inOrder { [runner] in
            runner.needsSpace = false
            if chat { try await link.send(command: VozKeyProtocol.setChatMode(slot: active, false)) }
            do {
                try await link.sendTyped(text: text)
            } catch {
                if chat { try? await link.send(command: VozKeyProtocol.setChatMode(slot: active, true)) }
                throw error
            }
            if chat { try await link.send(command: VozKeyProtocol.setChatMode(slot: active, true)) }
        }
    }

    /// The password, after Face ID.
    func reveal(_ credential: Credential) async throws -> String {
        guard await authenticator.authenticate(reason: String(localized: "Ver la contraseña de \(credential.name)")) else {
            throw Failure.denied
        }
        return try store.password(of: credential.id)
    }
}
