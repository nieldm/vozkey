import Foundation
import Observation

/// «Spotify»: plays, pauses, skips, searches and plays, saves the current track and says what is
/// playing, on whatever device the user's Spotify plays (Premium). Its tokens live in its `SecretStore`.
@Observable
final class SpotifyPlugin: VozKeyPlugin, ProvidesVoiceCommands, ProvidesPadActions, ProvidesSettings {
    static let play: PluginActionID = "play"
    static let pause: PluginActionID = "pause"
    static let toggle: PluginActionID = "toggle"
    static let next: PluginActionID = "next"
    static let previous: PluginActionID = "previous"
    static let search: PluginActionID = "search"
    static let like: PluginActionID = "like"
    static let nowPlaying: PluginActionID = "now-playing"

    let id: PluginID = "spotify"
    let name = "Spotify"
    @ObservationIgnored private var context: PluginContext?
    @ObservationIgnored let client: SpotifyClient
    var auth: SpotifyAuth { client.auth }
    /// The user is logged in; the settings screen follows it.
    private(set) var loggedIn = false

    let voiceCommands = [
        PluginVoiceCommand(action: play, title: String(localized: "Reproducir"), spanish: ["reproduce spotify"], english: ["play spotify"]),
        PluginVoiceCommand(action: pause, title: String(localized: "Pausa"), spanish: ["pausa spotify"], english: ["pause spotify"]),
        PluginVoiceCommand(action: next, title: String(localized: "Siguiente canción"), spanish: ["siguiente canción"], english: ["next song"]),
        PluginVoiceCommand(action: previous, title: String(localized: "Canción anterior"), spanish: ["canción anterior"],
                           english: ["previous song"]),
        PluginVoiceCommand(action: search, title: String(localized: "Pon… en Spotify"), spanish: ["en spotify"], english: ["on spotify"],
                           takesText: true, leadingVerbs: SpotifyPlugin.verbs, maxTextLength: 100),
        PluginVoiceCommand(action: like, title: String(localized: "Me gusta"), spanish: ["me gusta esta canción"], english: ["like this song"]),
        PluginVoiceCommand(action: nowPlaying, title: String(localized: "Qué suena"), spanish: ["qué suena"], english: ["what's playing"]),
    ]
    let padActions = [
        PluginPadAction(action: toggle, title: String(localized: "Reproducir o pausar"), symbol: "playpause"),
        PluginPadAction(action: previous, title: String(localized: "Canción anterior"), symbol: "backward"),
        PluginPadAction(action: next, title: String(localized: "Siguiente canción"), symbol: "forward"),
        PluginPadAction(action: like, title: String(localized: "Me gusta"), symbol: "heart"),
        PluginPadAction(action: nowPlaying, title: String(localized: "Qué suena"), symbol: "music.note"),
    ]

    init(clientID: String = SpotifyConfig.bundleClientID, http: any SpotifyHTTP = URLSession.shared, now: @escaping () -> Date = Date.init) {
        var secrets: () -> (any SecretStore)? = { nil }
        let auth = SpotifyAuth(clientID: clientID, http: http, secrets: { secrets() }, now: now)
        client = SpotifyClient(auth: auth, http: http)
        secrets = { [weak self] in self?.context?.secrets }
    }

    func activate(context: PluginContext) {
        self.context = context
        loggedIn = auth.token != nil
    }

    func deactivate() {
        context = nil
        loggedIn = false
    }

    /// Logs in from Ajustes; `authenticate` shows Spotify's page and returns the callback URL.
    func login(authenticate: (URL) async throws -> URL) async throws {
        try await auth.login(authenticate: authenticate)
        loggedIn = auth.token != nil
    }

    func handle(_ action: PluginActionID, args: PluginArgs) async throws {
        guard let context else { return }
        do {
            guard auth.isConfigured else { throw SpotifyError.notConfigured }
            if let answer = try await run(action, args: args) {
                context.show(answer)
                await context.speak(answer)
            }
        } catch let error as SpotifyError {
            if error == .notLoggedIn { loggedIn = false }
            context.show(error.localizedDescription)
            throw error
        }
    }

    /// Runs one action; returns what to say aloud, if anything.
    private func run(_ action: PluginActionID, args: PluginArgs) async throws -> String? {
        let english = context?.locale.language.languageCode == .english
        switch action {
        case Self.play: try await client.send(.play(uri: nil))
        case Self.pause: try await client.send(.pause)
        case Self.toggle:
            try await client.send(client.isPlaying() ? .pause : .play(uri: nil))
        case Self.next: try await client.send(.next)
        case Self.previous: try await client.send(.previous)
        case Self.search: try await playSearch(args["text"] ?? "")
        case Self.like: try await likeCurrent()
        case Self.nowPlaying:
            guard let track = try await client.current() else { return english ? "Nothing is playing" : "No suena nada" }
            return Self.describe(track, english: english)
        default: break
        }
        return nil
    }

    private func playSearch(_ text: String) async throws {
        let query = Self.query(text)
        guard !query.isEmpty, let uri = try await client.search(query) else { throw SpotifyError.notFound(query) }
        try await client.send(.play(uri: uri))
    }

    private func likeCurrent() async throws {
        guard let track = try await client.current() else { throw SpotifyError.nothingPlaying }
        try await client.send(.save(uri: track.uri))
        context?.show(String(localized: "Guardada: \(track.name)"))
    }

    /// The words a search starts with: «pon Malamente en Spotify». Longest first.
    static let verbs = ["ponme", "pon", "reproduce", "play", "put on"]

    /// «pon Bohemian Rhapsody» → «Bohemian Rhapsody»: the words before «en Spotify» without the verb.
    static func query(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for verb in verbs {
            let words = verb.split(separator: " ").count
            let spoken = trimmed.split(separator: " ", maxSplits: words, omittingEmptySubsequences: true)
            let said = spoken.prefix(words).map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
            guard spoken.count > words, said == verb.split(separator: " ").map(String.init) else { continue }
            return String(spoken[words]).trimmingCharacters(in: .whitespaces)
        }
        return trimmed
    }

    /// «Suena Malamente, de Rosalía».
    static func describe(_ track: SpotifyTrack, english: Bool) -> String {
        let by = ListFormatter.localizedString(byJoining: track.artists)
        if english { return by.isEmpty ? "Playing \(track.name)" : "Playing \(track.name) by \(by)" }
        return by.isEmpty ? "Suena \(track.name)" : "Suena \(track.name), de \(by)"
    }
}
