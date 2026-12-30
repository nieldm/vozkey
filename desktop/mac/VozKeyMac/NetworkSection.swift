import AppKit
import SwiftUI

/// The menu's part for the Mac por la red: the switch, pairing with its code, the paired
/// iPhone and the Accessibility the typing needs.
struct NetworkSection: View {
    @Bindable var server: NetworkServer
    let trusted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Teclear desde el iPhone por la wifi", isOn: $server.enabled)
            switch server.phase {
            case .off:
                EmptyView()
            case .unpaired:
                Text("Sin placa, el iPhone puede teclear en este Mac por la wifi.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Emparejar iPhone") { server.startPairing() }
            case .waiting, .connected:
                Label(server.connected ? "Conectado: \(server.phone ?? "iPhone")" : "Esperando a \(server.phone ?? "el iPhone")",
                      systemImage: "iphone")
                    .foregroundStyle(server.connected ? .green : .secondary)
                HStack {
                    Button("Emparejar otro") { server.startPairing() }
                    Button("Olvidar iPhone") { server.forget() }
                }
            case .pairing(let code):
                Text("En el iPhone: Ajustes › Mac por la red, toca este Mac y escribe")
                    .font(.caption)
                Text(code).font(.system(.largeTitle, design: .monospaced)).textSelection(.enabled)
                Button("Cancelar") { server.cancelPairing() }
            }
            if server.enabled, server.phone != nil, !trusted {
                Text("Para teclear lo que llega del iPhone, VozKey necesita el permiso de Accesibilidad")
                    .font(.caption).foregroundStyle(.orange)
                Button("Abrir Accesibilidad") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
            }
            if let error = server.lastError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        }
    }
}

extension NetworkBoard {
    /// The name, icon and chat mode the iPhone set last.
    static func saved(_ defaults: UserDefaults = .standard) -> NetworkBoard {
        var board = NetworkBoard(name: defaults.string(forKey: "networkName") ?? Host.current().localizedName ?? "Mac")
        board.icon = defaults.string(forKey: "networkIcon") ?? board.icon
        board.chat = defaults.bool(forKey: "networkChat")
        return board
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(name, forKey: "networkName")
        defaults.set(icon, forKey: "networkIcon")
        defaults.set(chat, forKey: "networkChat")
    }
}
