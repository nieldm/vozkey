import Citadel
import Foundation
import NIOCore

/// Why talking to hc failed, in words the settings screen can show.
enum HcProblem: Equatable {
    case keyRejected
    case macUnreachable
    case hostKeyChanged
    case hcNotFound
    case other(String)

    /// SSH and hc errors to a reason: the Mac refused the key, could not be reached, has another
    /// host key, has no `hc`, or anything else with its own description.
    static func from(_ error: Error) -> HcProblem {
        if let problem = error as? HcProblem { return problem }
        if let error = error as? HcError {
            switch error {
            case .hostKeyChanged: return .hostKeyChanged
            case .hcNotFound: return .hcNotFound
            default: return .other(error.localizedDescription)
            }
        }
        if let error = error as? SSHClientError, error == .allAuthenticationOptionsFailed { return .keyRejected }
        if error is ChannelError || error is IOError { return .macUnreachable }
        let type = String(reflecting: Swift.type(of: error))
        if ["NIOConnectionError", "NWError", "SocketAddressError", "ConnectTimeout"].contains(where: type.contains) {
            return .macUnreachable
        }
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain || ns.domain == NSURLErrorDomain { return .macUnreachable }
        return .other(error.localizedDescription)
    }

    var reason: String {
        switch self {
        case .keyRejected: String(localized: "El Mac rechazó la clave de este iPhone. Revisa que esté en ~/.ssh/authorized_keys.")
        case .macUnreachable:
            String(localized: "No se llega al Mac. Revisa que esté encendido, en tu red o en Tailscale, y con «Inicio de sesión remoto».")
        case .hostKeyChanged: String(localized: "La huella del Mac no es la guardada. Si lo cambiaste o reinstalaste, olvida su huella en Conexión.")
        case .hcNotFound: String(localized: "El Mac no tiene hc instalado, o no está en ~/.local/bin ni en Homebrew.")
        case .other(let text): text
        }
    }
}

/// One settings action: not started, running (no second tap), done, or failed with its reason.
enum HcActionState: Equatable {
    case idle, running, done
    case failed(HcProblem)

    var isRunning: Bool { self == .running }
}

/// The connection with the core, for the status card.
enum HcConnection: Equatable {
    /// No Mac or no user yet.
    case notConfigured
    /// Configured but not tried yet.
    case idle
    case connecting
    /// `at`: when the list of Agentes last came.
    case connected(at: Date)
    case failed(HcProblem)
}

extension HcKey {
    /// `ssh-ed25519 AAAA…L9t3 VozKey`: the line shortened for the screen.
    static func abbreviated(_ line: String) -> String {
        let parts = line.split(separator: " ").map(String.init)
        guard parts.count >= 2, parts[1].count > 8 else { return line }
        let key = parts[1]
        return ([parts[0], "\(key.prefix(4))…\(key.suffix(4))"] + parts.dropFirst(2)).joined(separator: " ")
    }
}

extension HcTerminal {
    /// The name shown under the voice name: the one it has without it.
    var realName: String {
        [name, place, title].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? address
    }
}
