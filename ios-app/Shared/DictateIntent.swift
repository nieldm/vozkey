import AppIntents
import Foundation

/// Abre VozKey ya escuchando: Siri, el botón de acción y el control del Centro de control.
/// Vive en Shared porque el control (extensión) necesita el tipo; con `openAppWhenRun`,
/// `perform` corre siempre en la app.
struct DictateIntent: AppIntent {
    static let title: LocalizedStringResource = "Dictar en VozKey"
    static let description = IntentDescription("Abre VozKey y empieza a grabar, en el hueco que digas o en el activo.")
    static let openAppWhenRun = true

    @Parameter(title: "Hueco")
    var target: TargetEntity?

    init() {}

    init(target: TargetEntity?) {
        self.target = target
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Dictar en \(\.$target)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        DictateRequest.post(target: target.map { UInt8(clamping: $0.id) })
        return .result()
    }
}

/// Lo que un intent pide a la app abierta: grabar, y antes elegir un hueco si lo dijo.
@MainActor
enum DictateRequest {
    struct Request: Equatable {
        /// El hueco que elegir antes de grabar; nil graba en el activo.
        var target: UInt8?
    }

    static var pending: Request?
    static let notification = Notification.Name("VozKeyDictateRequest")

    static func post(target: UInt8?) {
        pending = Request(target: target)
        NotificationCenter.default.post(name: notification, object: nil)
    }

    /// La petición pendiente, una sola vez.
    static func take() -> Request? {
        defer { pending = nil }
        return pending
    }
}

/// Un hueco de la placa, para decirlo a Siri: «Dicta en Mac con VozKey».
nonisolated struct TargetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Hueco"
    static let defaultQuery = TargetEntityQuery()

    let id: Int
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ target: VoiceTarget) {
        id = target.id
        name = target.name
    }
}

nonisolated struct TargetEntityQuery: EntityStringQuery {
    func entities(for identifiers: [Int]) async throws -> [TargetEntity] {
        Self.entities(VoiceTargets.load(), ids: identifiers)
    }

    func entities(matching string: String) async throws -> [TargetEntity] {
        Self.entities(VoiceTargets.load(), matching: string)
    }

    func suggestedEntities() async throws -> [TargetEntity] {
        VoiceTargets.load().map(TargetEntity.init)
    }

    static func entities(_ list: [VoiceTarget], ids: [Int]) -> [TargetEntity] {
        ids.compactMap { id in list.first { $0.id == id }.map(TargetEntity.init) }
    }

    /// Sin distinguir mayúsculas ni acentos: Siri escribe «Pc» o «oficina» a su manera.
    static func entities(_ list: [VoiceTarget], matching string: String) -> [TargetEntity] {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let query = string.trimmingCharacters(in: .whitespaces)
        return list.filter { $0.name.range(of: query, options: options) != nil }.map(TargetEntity.init)
    }
}

/// El hueco y su nombre, como lo guarda la app para que Siri y la extensión lo lean.
nonisolated struct VoiceTarget: Codable, Hashable, Sendable {
    var id: Int
    var name: String
}

/// La lista de huecos para la voz, en el App Group. La extensión no compila `SettingsStorage`,
/// así que este archivo lee y escribe `UserDefaults` directamente, en su propia clave.
nonisolated enum VoiceTargets {
    static let key = "VozKeyVoiceTargets"

    static var defaults: UserDefaults? { UserDefaults(suiteName: "group.com.nieldm.vozkey") }

    static func load(from defaults: UserDefaults? = defaults) -> [VoiceTarget] {
        guard let data = defaults?.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([VoiceTarget].self, from: data)) ?? []
    }

    /// True si la lista cambió.
    @discardableResult
    static func save(_ list: [VoiceTarget], to defaults: UserDefaults? = defaults) -> Bool {
        guard list != load(from: defaults), let data = try? JSONEncoder().encode(list) else { return false }
        defaults?.set(data, forKey: key)
        return true
    }
}
