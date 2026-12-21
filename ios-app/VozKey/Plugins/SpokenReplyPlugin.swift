import Foundation
import Observation

/// «Respuesta hablada»: says the time, or repeats the last dictation, aloud in the dictation
/// language and on the status line. Its answers are in English when the dictation is in English
/// and in Spanish otherwise, as the command words are.
@Observable
final class SpokenReplyPlugin: VozKeyPlugin, ProvidesVoiceCommands, ProvidesPadActions, ProvidesSettings {
    static let rateKey = StorageKey("rate", default: 1.0)
    static let rates = 0.5...1.5
    static let time: PluginActionID = "time"
    static let `repeat`: PluginActionID = "repeat"

    let id: PluginID = "spoken-reply"
    let name = String(localized: "Respuesta hablada")
    private var context: PluginContext?
    @ObservationIgnored private let now: () -> Date

    /// How fast it speaks; 1 is the system's normal pace.
    var rate = rateKey.defaultValue {
        didSet { context?.settings[Self.rateKey] = rate }
    }

    let voiceCommands = [
        PluginVoiceCommand(action: time, title: String(localized: "Qué hora es"), spanish: ["qué hora es"], english: ["what time is it"]),
        PluginVoiceCommand(action: `repeat`, title: String(localized: "Repetir"), spanish: ["repite"], english: ["repeat"]),
    ]
    let padActions = [
        PluginPadAction(action: time, title: String(localized: "Qué hora es"), symbol: "clock"),
        PluginPadAction(action: `repeat`, title: String(localized: "Repetir"), symbol: "repeat"),
    ]

    init(now: @escaping () -> Date = Date.init) { self.now = now }

    func activate(context: PluginContext) {
        self.context = context
        rate = context.settings[Self.rateKey]
    }

    func deactivate() { context = nil }

    func handle(_ action: PluginActionID, args: PluginArgs) async throws {
        guard let context else { return }
        let english = context.locale.language.languageCode == .english
        let answer: String
        switch action {
        case Self.time: answer = Self.sayTime(now(), locale: context.locale)
        case Self.repeat: answer = context.lastDictation ?? (english ? "Nothing to repeat" : "No hay nada que repetir")
        default: return
        }
        context.show(answer)
        await context.speak(answer, rate: rate)
    }

    /// «Probar voz»: a sample at the chosen rate.
    func tryVoice() async {
        guard let context else { return }
        let english = context.locale.language.languageCode == .english
        await context.speak(english ? "This is how I sound." : "Así sueno.", rate: rate)
    }

    /// «Son las 14:05», «Es la 1:05», «It's 2:05 PM», in the clock format of `locale`.
    static func sayTime(_ date: Date, locale: Locale) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = locale
        let time = date.formatted(style)
        if locale.language.languageCode == .english { return "It's \(time)" }
        return time.hasPrefix("1:") || time.hasPrefix("01:") ? "Es la \(time)" : "Son las \(time)"
    }
}
