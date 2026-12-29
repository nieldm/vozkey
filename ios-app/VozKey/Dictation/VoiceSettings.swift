import Foundation
import Observation

/// Which voice says the app's answers: the system's, or Kitten on the iPhone.
nonisolated enum VoiceEngine: String, CaseIterable, Identifiable, Codable, Sendable {
    case system, kitten
    var id: Self { self }
}

/// The voice of every answer (plugins, the Llamada, the Ayudante), chosen in «Respuesta hablada».
/// The system voice is the default; Kitten speaks only in Spanish and once its model is on the phone.
@Observable
final class VoiceSettings {
    static let shared = VoiceSettings()

    private static let engineKey = StorageKey("voiceSettings.engine", default: VoiceEngine.system)
    private static let kittenVoiceKey = StorageKey("voiceSettings.kittenVoice", default: KittenVoice.sofia)

    var engine: VoiceEngine {
        didSet {
            storage[Self.engineKey] = engine
            // Back to the system voice: Kitten's memory is let go.
            if engine != .kitten { Task { await KittenModels.shared.unload() } }
        }
    }

    var kittenVoice: KittenVoice { didSet { storage[Self.kittenVoiceKey] = kittenVoice } }

    private let storage: any SettingsStorage

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        engine = storage[Self.engineKey]
        kittenVoice = storage[Self.kittenVoiceKey]
    }
}
