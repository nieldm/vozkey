import Foundation

/// A notice for the phone's Notification Center, as the Mac sends it:
/// `vozkey://aviso?id=…&titulo=…&texto=…&agente=t21` (scripts/notify.sh opens that link in the running app).
struct Notice: Equatable, Sendable {
    let id: String
    let title: String
    let body: String
    /// The terminal address of the Agente that sent it (`t21`, `piepi/t3`): tapping the notice opens its chat.
    let agent: String?

    init(id: String = UUID().uuidString, title: String = "VozKey", body: String, agent: String? = nil) {
        self.id = id
        self.title = title
        self.body = body
        self.agent = agent
    }

    /// The notice in a `vozkey://aviso` link, or nil for any other link or one without text.
    init?(url: URL) {
        guard url.scheme == "vozkey", url.host() == "aviso",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let body = value("texto") else { return nil }
        self.init(id: value("id") ?? UUID().uuidString, title: value("titulo") ?? "VozKey", body: body,
                  agent: value("agente"))
    }
}

/// What became of a notice, written where scripts/notify.sh reads it back
/// (`Library/Caches/ultimo-aviso.json` in the app's container).
struct NoticeOutcome: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case authorized, denied, notDetermined, failed }

    let id: String
    var status: Status
    var delivered: Bool
    var error: String?

    static var file: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appending(path: "ultimo-aviso.json")
    }
}
