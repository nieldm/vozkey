import Foundation
import Observation

/// A Credencial of the Llavero: what the list shows. Its password is a separate secret, read only
/// to type or reveal it.
struct Credential: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var username: String
    /// «Usuario + Tab + contraseña» ends with Enter.
    var pressEnter = false
}

/// What one send types.
enum CredentialPart: CaseIterable, Sendable {
    case login, username, password

    /// The text the board types: it turns `\t` into Tab and `\n` into Enter.
    func keystrokes(username: String, password: String, pressEnter: Bool) -> String {
        switch self {
        case .login: username + "\t" + password + (pressEnter ? "\n" : "")
        case .username: username
        case .password: password
        }
    }
}

/// The Llavero. Everything lives in the Keychain of this iPhone, never in `SettingsStorage`, so
/// no `.vozkey` backup holds a name, a username or a password: the index of Credenciales is
/// one secret and each password another, named by the Credencial's id.
@Observable
final class CredentialStore {
    static let shared = CredentialStore()

    private(set) var items: [Credential]
    private let secrets: any SecretStore
    private static let indexName = "index"

    init(secrets: any SecretStore = KeychainSecretStore(namespace: "credentials")) {
        self.secrets = secrets
        items = (try? secrets.read(Self.indexName)).flatMap { try? JSONDecoder().decode([Credential].self, from: $0) } ?? []
    }

    func add(_ credential: Credential, password: String) throws {
        try secrets.write(Data(password.utf8), for: credential.id.uuidString)
        try saveIndex(items + [credential])
    }

    /// `password` nil keeps the saved one.
    func update(_ credential: Credential, password: String?) throws {
        if let password { try secrets.write(Data(password.utf8), for: credential.id.uuidString) }
        try saveIndex(items.map { $0.id == credential.id ? credential : $0 })
    }

    func delete(_ id: Credential.ID) throws {
        try secrets.delete(id.uuidString)
        try saveIndex(items.filter { $0.id != id })
    }

    /// "" when none is saved.
    func password(of id: Credential.ID) throws -> String {
        try secrets.read(id.uuidString).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private func saveIndex(_ new: [Credential]) throws {
        try secrets.write(JSONEncoder().encode(new), for: Self.indexName)
        items = new
    }
}
