import Foundation

/// A Plugin's id: unique in the app and stable across versions, since it names the plugin's
/// saved data («plugin.<id>.»). Letters, digits and «-» only.
struct PluginID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(stringLiteral value: String) { rawValue = value }
}

/// One thing a plugin does («next», «play»), named by the plugin.
struct PluginActionID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(stringLiteral value: String) { rawValue = value }
}

/// What a plugin action receives besides its id, saved with the Comando de voz or the pad button.
typealias PluginArgs = [String: String]

/// A module compiled into the app that adds Comandos de voz, pad buttons, settings or spoken
/// answers. It adopts only the capabilities it needs: `ProvidesVoiceCommands`, `ProvidesPadActions`,
/// `ProvidesSettings` and `HandlesActions`. It never sees the board: `PluginContext` is its only way out.
protocol VozKeyPlugin: AnyObject {
    var id: PluginID { get }
    var name: String { get }
    /// The user turned it on, or the app started with it on.
    func activate(context: PluginContext)
    /// The user turned it off. Its saved data stays until «Olvidar cuenta».
    func deactivate()
}

/// Runs the plugin's actions, from a Comando de voz or a pad button.
protocol HandlesActions: VozKeyPlugin {
    func handle(_ action: PluginActionID, args: PluginArgs) async throws
}

/// The spoken phrases of one plugin action, per `CommandLexicon` grammar. The plugin declares
/// its defaults; the user may change them in Ajustes > Plugins (`PluginRegistry.voiceCommands(of:)`).
struct PluginVoiceCommand: Hashable, Sendable {
    var action: PluginActionID
    var args: PluginArgs = [:]
    /// Its name in Ajustes > Plugins: «Qué hora es».
    var title: String
    var spanish: [String]
    var english: [String]
    /// The words said before the phrase are its argument «text», not dictation: «pon Rosalía en
    /// Spotify» runs the command with «pon Rosalía» and types nothing.
    var takesText = false
    /// With `takesText`, the text must start with one of these words («pon», «play»), in any
    /// grammar, or the phrase is dictation. Empty: any text.
    var leadingVerbs: [String] = []
    /// With `takesText`, a longer text is dictation, not the command's argument.
    var maxTextLength: Int?

    /// Names the command in the saved phrases: its action and arguments, unique in its plugin.
    var key: String {
        ([action.rawValue] + args.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }).joined(separator: "&")
    }
}

/// The phrases the user gave one plugin command, saved in the plugin's settings.
struct PluginPhrases: Codable, Hashable, Sendable {
    var spanish: [String]
    var english: [String]
}

protocol ProvidesVoiceCommands: HandlesActions {
    /// The default phrases of each command. Their `key`s differ.
    var voiceCommands: [PluginVoiceCommand] { get }
}

/// A pad button the plugin offers.
struct PluginPadAction: Hashable, Sendable {
    var action: PluginActionID
    var args: PluginArgs = [:]
    var title: String
    var symbol: String
}

/// Takes «dile a <name> …» when the name is one of its own (a Terminal de hc) and no hueco of the board.
protocol ClaimsDirectedMessages: HandlesActions {
    /// The action for `words`, all that was said after «dile a», or nil when they start with no name it knows.
    func directedAction(_ words: String) -> (action: PluginActionID, args: PluginArgs)?
}

protocol ProvidesPadActions: HandlesActions {
    var padActions: [PluginPadAction] { get }
}

/// A voice a plugin asks for, in no engine's terms: an Agente's, by its name. Each engine says it in one of its own
/// voices of that gender, and `variant` picks which, so two Agentes of one gender may sound apart.
nonisolated struct PluginVoice: Hashable, Sendable, Identifiable, RawRepresentable {
    enum Gender: String, Sendable { case female, male }
    let gender: Gender
    /// 0 or 1: each engine has two voices of each gender, or takes it modulo the ones it has.
    let variant: Int

    static func female(_ variant: Int) -> PluginVoice { PluginVoice(gender: .female, variant: variant) }
    static func male(_ variant: Int) -> PluginVoice { PluginVoice(gender: .male, variant: variant) }
    /// The four a picker offers.
    static let all = [female(0), female(1), male(0), male(1)]

    init(gender: Gender, variant: Int) {
        self.gender = gender
        self.variant = variant
    }

    /// «female-0», as a plugin saves it.
    var rawValue: String { "\(gender.rawValue)-\(variant)" }
    init?(rawValue: String) {
        let parts = rawValue.split(separator: "-")
        guard parts.count == 2, let gender = Gender(rawValue: String(parts[0])), let variant = Int(parts[1]), variant >= 0 else { return nil }
        self.init(gender: gender, variant: variant)
    }

    var id: String { rawValue }
    /// Its name in no engine: «Femenina 1».
    var name: String {
        switch gender {
        case .female: String(localized: "Femenina \(variant + 1)")
        case .male: String(localized: "Masculina \(variant + 1)")
        }
    }
}

/// What a plugin may do outside itself: type, speak and show, and keep its own settings and
/// secrets. Each output goes to what the app wired in `PluginRegistry.outputs` at the time of the call.
struct PluginContext {
    let outputs: () -> PluginOutputs
    /// Settings under «plugin.<id>.». The app keeps the phrases the user edited there too, as «voiceCommands».
    let settings: any SettingsStorage
    /// Secrets in the Keychain namespace «plugin.<id>».
    let secrets: any SecretStore

    /// Types `text` on the active target as written.
    func type(_ text: String) async throws { try await outputs().type(text) }
    /// Says `text` aloud in the voice of the dictation language, at `rate` (1 is the normal pace): in `voice` when
    /// the words are someone's own (an Agente's), else in the voice of «Respuesta hablada».
    /// Dictation stops first. It returns once the voice starts, not when it ends.
    func speak(_ text: String, rate: Double = 1, voice: PluginVoice? = nil) async { await outputs().speak(text, rate, voice) }
    /// In a Llamada: says `text` like `speak`, waits until it is said, then listens again.
    func reply(_ text: String, voice: PluginVoice? = nil) async { await outputs().reply(text, voice) }
    /// What the app's voice calls `voice` now: «Sofia» with Kitten, «Femenina 1» with the system voice.
    func voiceName(_ voice: PluginVoice) -> String { outputs().voiceName(voice) }
    /// Starts listening, as the mic button does, if it is not already.
    func listen() async { await outputs().listen() }
    /// A long text in one or two spoken sentences, by the Pulir model; nil when it cannot.
    func summarize(_ text: String) async -> String? { await outputs().summarize(text) }
    /// What was said, turned by the Pulir model into what a command needs, as `instructions` tell it; nil when it cannot.
    func prepare(_ text: String, instructions: String) async -> String? { await outputs().prepare(text, instructions) }
    /// Shows `text` on the status line of the main screen.
    func show(_ text: String) { outputs().show(text) }
    /// A notification with `title` and `body` while the app is not on screen (nothing while it is); tapping it
    /// opens the chat of the Agente at the terminal `opens`.
    func notify(_ title: String, _ body: String, opens agent: String? = nil) { outputs().notify(title, body, agent) }
    /// The dictation language, for answers said in it.
    var locale: Locale { outputs().locale() }
    /// The last dictated text in the Historial, if any.
    var lastDictation: String? { outputs().lastDictation() }
    /// The names of the board's huecos: a «dile a» with one of them goes to the hueco, not to a plugin.
    var huecoNames: [String] { outputs().huecoNames() }
}

/// The app's side of `PluginContext`: where its outputs go and what it may read. Until the main
/// screen wires it, outputs go nowhere and there is nothing to read.
struct PluginOutputs {
    var type: (String) async throws -> Void = { _ in }
    var speak: (String, Double, PluginVoice?) async -> Void = { _, _, _ in }
    var show: (String) -> Void = { _ in }
    var notify: (String, String, String?) -> Void = { _, _, _ in }
    var locale: () -> Locale = { .current }
    var lastDictation: () -> String? = { nil }
    var huecoNames: () -> [String] = { [] }
    var reply: (String, PluginVoice?) async -> Void = { _, _ in }
    var voiceName: (PluginVoice) -> String = \.name
    var listen: () async -> Void = {}
    var summarize: (String) async -> String? = { _ in nil }
    var prepare: (String, String) async -> String? = { _, _ in nil }
}
