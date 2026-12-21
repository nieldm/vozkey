import Foundation
import Testing
@testable import VozKey

/// Spotify: PKCE, tokens kept fresh in its SecretStore, the Web API requests, and its commands.
struct SpotifyTests {
    final class FakeHTTP: SpotifyHTTP {
        var responses: [(String, Int)] = []
        var requests: [URLRequest] = []
        func send(_ request: URLRequest) async throws -> (Data, Int) {
            requests.append(request)
            let (body, status) = responses.isEmpty ? ("", 204) : responses.removeFirst()
            return (Data(body.utf8), status)
        }
        var paths: [String] { requests.map { "\($0.httpMethod ?? "") \($0.url!.path())" } }
    }

    final class Outputs {
        var shown: [String] = []
        var said: [String] = []
    }

    static let start = Date(timeIntervalSince1970: 1_000_000)
    let storage = InMemoryStorage()
    let secrets = InMemorySecretStore()
    let http = FakeHTTP()
    let outputs = Outputs()

    func setUp(clientID: String = "abc", token: SpotifyToken? = SpotifyToken(access: "A", refresh: "R", expires: start + 3600),
               now: Date = start) throws -> (SpotifyPlugin, PluginRegistry) {
        if let token { try secrets.write(JSONEncoder().encode(token), for: SpotifyAuth.tokenKey) }
        let plugin = SpotifyPlugin(clientID: clientID, http: http) { now }
        let r = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage, secrets: { [secrets] _ in secrets })
        r.setActive("spotify", true)
        r.outputs = PluginOutputs(speak: { [outputs] text, _ in outputs.said.append(text) }, show: { [outputs] in outputs.shown.append($0) },
                                  locale: { Locale(identifier: "es-ES") })
        return (plugin, r)
    }

    @Test func pkceChallengeIsTheRFCExample() {
        #expect(SpotifyPKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let random = SpotifyPKCE.random().verifier
        #expect(random.count == 64)
        #expect(random != SpotifyPKCE.random().verifier)
    }

    @Test func loginExchangesTheCodeWithTheVerifierAndSavesTheTokens() async throws {
        let (plugin, _) = try setUp(token: nil)
        http.responses = [(#"{"access_token":"A1","expires_in":3600,"refresh_token":"R1"}"#, 200)]
        var page: URL?
        try await plugin.login { url in
            page = url
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "state" }!.value!
            return URL(string: "vozkey://spotify-callback?code=C&state=\(state)")!
        }
        let query = URLComponents(url: try #require(page), resolvingAgainstBaseURL: false)!.queryItems!
        #expect(query.contains(.init(name: "redirect_uri", value: "vozkey://spotify-callback")))
        #expect(query.contains(.init(name: "code_challenge_method", value: "S256")))
        let body = String(decoding: try #require(http.requests.first?.httpBody), as: UTF8.self)
        #expect(body.contains("grant_type=authorization_code") && body.contains("code=C") && body.contains("client_id=abc"))
        #expect(body.contains("code_verifier="))
        #expect(plugin.auth.token == SpotifyToken(access: "A1", refresh: "R1", expires: Self.start + 3600))
        #expect(plugin.loggedIn)
    }

    @Test func aWrongStateIsRejected() async throws {
        let (plugin, _) = try setUp(token: nil)
        await #expect(throws: SpotifyError.loginFailed) {
            try await plugin.login { _ in URL(string: "vozkey://spotify-callback?code=C&state=other")! }
        }
        #expect(http.requests.isEmpty)
    }

    @Test func anExpiredTokenIsRenewedKeepingTheRefreshToken() async throws {
        let (plugin, r) = try setUp(token: SpotifyToken(access: "old", refresh: "R", expires: Self.start + 30))
        http.responses = [(#"{"access_token":"new","expires_in":3600}"#, 200), ("", 204)]
        #expect(await r.perform("spotify", "next", args: [:]) == .done)
        let body = String(decoding: http.requests[0].httpBody!, as: UTF8.self)
        #expect(body.contains("grant_type=refresh_token") && body.contains("refresh_token=R"))
        #expect(http.requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer new")
        #expect(plugin.auth.token?.refresh == "R")
    }

    @Test func a401RenewsOnceAndRetries() async throws {
        let (_, r) = try setUp()
        http.responses = [("", 401), (#"{"access_token":"new","expires_in":3600,"refresh_token":"R2"}"#, 200), ("", 204)]
        #expect(await r.perform("spotify", "pause", args: [:]) == .done)
        #expect(http.paths == ["PUT /v1/me/player/pause", "POST /api/token", "PUT /v1/me/player/pause"])
    }

    @Test func requestsAreBuiltForTheWebAPI() throws {
        let play = SpotifyEndpoint.play(uri: "spotify:track:1").request(token: "T")
        #expect(play.httpMethod == "PUT" && play.url?.absoluteString == "https://api.spotify.com/v1/me/player/play")
        #expect(play.value(forHTTPHeaderField: "Authorization") == "Bearer T")
        #expect(String(decoding: play.httpBody!, as: UTF8.self) == #"{"uris":["spotify:track:1"]}"#)
        #expect(SpotifyEndpoint.play(uri: nil).request(token: "T").httpBody == nil)
        #expect(SpotifyEndpoint.next.request(token: "T").httpMethod == "POST")
        #expect(SpotifyEndpoint.search("mala mujer").request(token: "T").url?.absoluteString
                == "https://api.spotify.com/v1/search?q=mala%20mujer&type=track&limit=1")
        #expect(SpotifyEndpoint.save(uri: "spotify:track:1").request(token: "T").url?.absoluteString
                == "https://api.spotify.com/v1/me/library?uris=spotify:track:1")
    }

    @Test func ponXSearchesAndPlaysWithoutTypingTheWords() async throws {
        let (_, r) = try setUp()
        let lexicon = CommandLexicon.for(.spanish, store: VoiceCommandStore(storage: storage), plugins: r)
        let parsed = try #require(VoiceCommand.parse("Pon Malamente en Spotify.", shortcuts: [], lexicon: lexicon))
        #expect(parsed.before.isEmpty)
        #expect(parsed.command == .plugin("spotify", "search", args: ["text": "Pon Malamente"]))
        #expect(lexicon.pluginConflicts(shortcuts: []).isEmpty)
        http.responses = [(#"{"tracks":{"items":[{"uri":"spotify:track:9"}]}}"#, 200), ("", 204)]
        #expect(await r.perform("spotify", "search", args: ["text": "Pon Malamente"]) == .done)
        #expect(http.requests[0].url?.query() == "q=Malamente&type=track&limit=1")
        #expect(http.paths.last == "PUT /v1/me/player/play")
    }

    @Test func theQueryDropsTheVerb() {
        #expect(SpotifyPlugin.query("pon Bohemian Rhapsody") == "Bohemian Rhapsody")
        #expect(SpotifyPlugin.query("Ponme algo de Rosalía,") == "algo de Rosalía")
        #expect(SpotifyPlugin.query("Bad Bunny") == "Bad Bunny")
    }

    @Test func whatIsPlayingIsSaidAloud() async throws {
        let (_, r) = try setUp()
        http.responses = [(#"{"is_playing":true,"item":{"name":"Malamente","uri":"spotify:track:9","artists":[{"name":"Rosalía"}]}}"#, 200)]
        #expect(await r.perform("spotify", "now-playing", args: [:]) == .done)
        #expect(outputs.said == ["Suena Malamente, de Rosalía"])
    }

    @Test func likeSavesTheCurrentTrack() async throws {
        let (_, r) = try setUp()
        http.responses = [(#"{"is_playing":true,"item":{"name":"Malamente","uri":"spotify:track:9"}}"#, 200), ("", 200)]
        #expect(await r.perform("spotify", "like", args: [:]) == .done)
        #expect(http.requests.last?.url?.absoluteString == "https://api.spotify.com/v1/me/library?uris=spotify:track:9")
    }

    @Test func thePadToggleAsksWhatPlaysFirst() async throws {
        let (_, r) = try setUp()
        http.responses = [(#"{"is_playing":true,"item":null}"#, 200), ("", 204)]
        _ = await r.perform("spotify", "toggle", args: [:])
        #expect(http.paths == ["GET /v1/me/player", "PUT /v1/me/player/pause"])
        http.requests = []
        http.responses = [("", 204), ("", 204)]
        _ = await r.perform("spotify", "toggle", args: [:])
        #expect(http.paths == ["GET /v1/me/player", "PUT /v1/me/player/play"])
    }

    @Test func noDeviceAndNoPremiumAreShownBriefly() async throws {
        let (_, r) = try setUp()
        http.responses = [("", 404)]
        #expect(await r.perform("spotify", "next", args: [:]) == .failed(SpotifyError.noActiveDevice.localizedDescription))
        http.responses = [("", 403)]
        #expect(await r.perform("spotify", "next", args: [:]) == .failed(SpotifyError.premiumRequired.localizedDescription))
        #expect(outputs.shown == [SpotifyError.noActiveDevice.localizedDescription, SpotifyError.premiumRequired.localizedDescription])
    }

    @Test func withoutAClientIDItSaysSoAndCallsNothing() async throws {
        let (plugin, r) = try setUp(clientID: "")
        #expect(!plugin.auth.isConfigured)
        #expect(await r.perform("spotify", "next", args: [:]) == .failed(SpotifyError.notConfigured.localizedDescription))
        #expect(http.requests.isEmpty)
    }

    @Test func forgettingTheAccountRemovesTheTokens() async throws {
        let (plugin, r) = try setUp()
        #expect(plugin.loggedIn)
        try r.forget("spotify")
        #expect(plugin.auth.token == nil)
        #expect(!plugin.loggedIn)
    }
}
