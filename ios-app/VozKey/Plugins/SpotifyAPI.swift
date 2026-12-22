import Foundation

/// The Spotify Web API calls the plugin makes. The player ones need Premium.
enum SpotifyEndpoint: Equatable {
    case player
    case currentlyPlaying
    case play(uri: String?)
    case pause, next, previous
    case search(String)
    case save(uri: String)

    static let base = URL(string: "https://api.spotify.com/v1")!

    func request(token: String) -> URLRequest {
        let (method, path, query): (String, String, [URLQueryItem]) = switch self {
        case .player: ("GET", "me/player", [])
        case .currentlyPlaying: ("GET", "me/player/currently-playing", [])
        case .play: ("PUT", "me/player/play", [])
        case .pause: ("PUT", "me/player/pause", [])
        case .next: ("POST", "me/player/next", [])
        case .previous: ("POST", "me/player/previous", [])
        case .search(let text): ("GET", "search", [.init(name: "q", value: text), .init(name: "type", value: "track"), .init(name: "limit", value: "1")])
        case .save(let uri): ("PUT", "me/library", [.init(name: "uris", value: uri)])
        }
        var url = URLComponents(url: Self.base.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { url.queryItems = query }
        var request = URLRequest(url: url.url!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if case .play(let uri?) = self {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(["uris": [uri]])
        }
        return request
    }
}

/// What is playing now.
struct SpotifyTrack: Equatable {
    var name: String
    var artists: [String]
    var uri: String
    var isPlaying: Bool
}

/// Calls the Web API with a fresh token, renews it once on a 401, and turns 403 and 404 into
/// «Premium» and «no active device».
final class SpotifyClient {
    let auth: SpotifyAuth
    private let http: any SpotifyHTTP

    init(auth: SpotifyAuth, http: any SpotifyHTTP) {
        self.auth = auth
        self.http = http
    }

    @discardableResult
    func send(_ endpoint: SpotifyEndpoint) async throws -> Data {
        var (data, status) = try await http.send(endpoint.request(token: auth.accessToken()))
        if status == 401 {
            (data, status) = try await http.send(endpoint.request(token: auth.refresh().access))
        }
        switch status {
        case 200..<300: return data
        case 401: throw SpotifyError.notLoggedIn
        case 403: throw SpotifyError.premiumRequired
        case 404: throw SpotifyError.noActiveDevice
        case 400: throw SpotifyError.badRequest
        default: throw SpotifyError.http(status)
        }
    }

    /// nil when nothing plays (204).
    func current() async throws -> SpotifyTrack? {
        try Self.track(from: await send(.currentlyPlaying))
    }

    /// The first track found for `text`.
    func search(_ text: String) async throws -> String? {
        struct Response: Decodable {
            struct Tracks: Decodable { let items: [Item] }
            struct Item: Decodable { let uri: String }
            let tracks: Tracks
        }
        return try JSONDecoder().decode(Response.self, from: await send(.search(text))).tracks.items.first?.uri
    }

    /// Whether something plays now (an ad or a podcast has no track but plays too).
    func isPlaying() async throws -> Bool {
        struct Response: Decodable { let is_playing: Bool }
        let data = try await send(.player)
        guard !data.isEmpty else { return false }
        return try JSONDecoder().decode(Response.self, from: data).is_playing
    }

    static func track(from data: Data) throws -> SpotifyTrack? {
        struct Response: Decodable {
            struct Item: Decodable {
                struct Artist: Decodable { let name: String }
                let name: String
                let uri: String
                let artists: [Artist]?
            }
            let is_playing: Bool
            let item: Item?
        }
        guard !data.isEmpty else { return nil }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let item = response.item else { return nil }
        return SpotifyTrack(name: item.name, artists: item.artists?.map(\.name) ?? [], uri: item.uri, isPlaying: response.is_playing)
    }
}
