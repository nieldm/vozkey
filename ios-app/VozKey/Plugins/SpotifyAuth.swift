import CryptoKit
import Foundation

/// Sends one HTTP request and returns the body and status. `URLSession` in the app, a fake in tests.
protocol SpotifyHTTP: AnyObject {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

extension URLSession: SpotifyHTTP {
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// The Spotify app of this build: its client ID comes from the `SpotifyClientID` Info.plist key
/// (build setting `SPOTIFY_CLIENT_ID`), empty until the user creates the app in the Spotify dashboard.
enum SpotifyConfig {
    static let redirectURI = "vozkey://spotify-callback"
    static let callbackScheme = "vozkey"
    static let scopes = "user-read-playback-state user-modify-playback-state user-read-currently-playing user-library-modify"

    static var bundleClientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String ?? "").trimmingCharacters(in: .whitespaces)
    }
}

/// A verifier and its S256 challenge, for one login (RFC 7636).
struct SpotifyPKCE: Equatable {
    let verifier: String
    var challenge: String { Self.challenge(for: verifier) }

    /// 64 random characters of the unreserved set.
    static func random() -> SpotifyPKCE {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return SpotifyPKCE(verifier: String((0..<64).map { _ in chars.randomElement()! }))
    }

    static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// The user's Spotify tokens, saved as one secret.
struct SpotifyToken: Codable, Equatable {
    var access: String
    var refresh: String
    var expires: Date
}

enum SpotifyError: LocalizedError, Equatable {
    case notConfigured, notLoggedIn, loginFailed, premiumRequired, noActiveDevice, nothingPlaying, notFound(String)
    case http(Int)
    /// 400: Spotify did not understand the request, usually a search.
    case badRequest

    var errorDescription: String? {
        switch self {
        case .notConfigured: String(localized: "Spotify no está configurado en esta compilación")
        case .notLoggedIn: String(localized: "Conecta tu cuenta de Spotify en Ajustes > Plugins")
        case .loginFailed: String(localized: "No se pudo conectar con Spotify")
        case .premiumRequired: String(localized: "Spotify Premium es necesario para controlar la reproducción")
        case .noActiveDevice: String(localized: "Abre Spotify en algún dispositivo")
        case .nothingPlaying: String(localized: "No suena nada")
        case .notFound(let query): String(localized: "No encontré «\(query)» en Spotify")
        case .badRequest: String(localized: "Spotify no entendió la búsqueda")
        case .http(let status): String(localized: "Spotify no pudo hacerlo ahora (error \(status))")
        }
    }
}

/// Logs in with OAuth PKCE (no server, no secret) and keeps the tokens fresh in the plugin's `SecretStore`.
final class SpotifyAuth {
    static let tokenKey = "token"
    static let tokenURL = URL(string: "https://accounts.spotify.com/api/token")!
    let clientID: String
    private let http: any SpotifyHTTP
    private let secrets: () -> (any SecretStore)?
    private let now: () -> Date

    init(clientID: String, http: any SpotifyHTTP, secrets: @escaping () -> (any SecretStore)?, now: @escaping () -> Date) {
        self.clientID = clientID
        self.http = http
        self.secrets = secrets
        self.now = now
    }

    var isConfigured: Bool { !clientID.isEmpty }

    var token: SpotifyToken? {
        guard let data = try? secrets()?.read(Self.tokenKey) else { return nil }
        return try? JSONDecoder().decode(SpotifyToken.self, from: data)
    }

    /// The page where the user approves VozKey.
    func authorizeURL(pkce: SpotifyPKCE, state: String) -> URL {
        var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
        url.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: SpotifyConfig.redirectURI), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: pkce.challenge), .init(name: "scope", value: SpotifyConfig.scopes),
            .init(name: "state", value: state),
        ]
        return url.url!
    }

    /// Logs in: `authenticate` shows the page and returns the callback URL.
    func login(authenticate: (URL) async throws -> URL) async throws {
        guard isConfigured else { throw SpotifyError.notConfigured }
        let pkce = SpotifyPKCE.random()
        let state = UUID().uuidString
        let callback = try await authenticate(authorizeURL(pkce: pkce, state: state))
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else { throw SpotifyError.loginFailed }
        try await requestToken(["grant_type": "authorization_code", "code": code,
                                "redirect_uri": SpotifyConfig.redirectURI, "code_verifier": pkce.verifier], keeping: nil)
    }

    /// A valid access token, renewed first when it expires within a minute.
    func accessToken() async throws -> String {
        guard let token else { throw SpotifyError.notLoggedIn }
        if token.expires > now().addingTimeInterval(60) { return token.access }
        return try await refresh().access
    }

    @discardableResult
    func refresh() async throws -> SpotifyToken {
        guard let token else { throw SpotifyError.notLoggedIn }
        return try await requestToken(["grant_type": "refresh_token", "refresh_token": token.refresh], keeping: token.refresh)
    }

    /// The token request; Spotify may leave the refresh token out when renewing, so the old one stays.
    func tokenRequest(_ form: [String: String]) -> URLRequest {
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = form.merging(["client_id": clientID]) { $1 }.sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = Data((body.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        return request
    }

    @discardableResult
    private func requestToken(_ form: [String: String], keeping refresh: String?) async throws -> SpotifyToken {
        struct Response: Decodable {
            let access_token: String
            let expires_in: Double
            let refresh_token: String?
        }
        let (data, status) = try await http.send(tokenRequest(form))
        guard status == 200, let response = try? JSONDecoder().decode(Response.self, from: data),
              let newRefresh = response.refresh_token ?? refresh else {
            if status == 400, refresh != nil { try? secrets()?.delete(Self.tokenKey) }
            throw status == 400 && refresh != nil ? SpotifyError.notLoggedIn : SpotifyError.loginFailed
        }
        let token = SpotifyToken(access: response.access_token, refresh: newRefresh, expires: now().addingTimeInterval(response.expires_in))
        try secrets()?.write(JSONEncoder().encode(token), for: Self.tokenKey)
        return token
    }
}
