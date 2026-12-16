import Foundation

enum SpotifyError: LocalizedError {
    case rateLimited(retryAfter: TimeInterval)
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .rateLimited: return "Spotify asked the app to slow down. Retrying shortly."
        case .http(403): return "Spotify refused the request (403). Make sure your Spotify account is added under User Management in the developer dashboard."
        case .http(404): return "No active Spotify device. Start playing something in Spotify."
        case .http(let code): return "Spotify error \(code)."
        }
    }
}

struct PlaybackState {
    let track: TrackInfo?
    /// Seconds into the track.
    let progress: TimeInterval
    let isPlaying: Bool
    /// When the position was measured (midpoint of the request).
    let capturedAt: Date
}

/// Reads what's playing on your Spotify account (any device: phone, car, speaker) via the Web API.
@MainActor
final class SpotifyClient {
    private let auth: SpotifyAuth
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    init(auth: SpotifyAuth) {
        self.auth = auth
    }

    /// nil means nothing is playing.
    func currentPlayback() async throws -> PlaybackState? {
        let url = URL(string: "https://api.spotify.com/v1/me/player/currently-playing?additional_types=track")!
        let started = Date()
        let (data, status) = try await send(url: url, method: "GET")
        let finished = Date()
        let capturedAt = started.addingTimeInterval(finished.timeIntervalSince(started) / 2)

        guard status != 204, !data.isEmpty else { return nil }
        let response = try decoder.decode(CurrentlyPlayingResponse.self, from: data)

        guard let item = response.item, (response.currentlyPlayingType ?? "track") == "track" else {
            // Ads, podcasts, or nothing loaded.
            return PlaybackState(track: nil, progress: 0, isPlaying: response.isPlaying, capturedAt: capturedAt)
        }
        let artists = item.artists.map(\.name)
        let track = TrackInfo(
            id: item.id ?? "local:\(item.name)|\(artists.joined(separator: ","))",
            title: item.name,
            artists: artists,
            album: item.album?.name ?? "",
            duration: TimeInterval(item.durationMs) / 1000,
            artworkURL: (item.album?.images ?? []).first.flatMap { URL(string: $0.url) }
        )
        return PlaybackState(
            track: track,
            progress: TimeInterval(response.progressMs ?? 0) / 1000,
            isPlaying: response.isPlaying,
            capturedAt: capturedAt
        )
    }

    func seek(to seconds: TimeInterval) async throws {
        let ms = Int((seconds * 1000).rounded())
        let url = URL(string: "https://api.spotify.com/v1/me/player/seek?position_ms=\(ms)")!
        _ = try await send(url: url, method: "PUT")
    }

    private func send(url: URL, method: String) async throws -> (Data, Int) {
        for attempt in 0..<2 {
            let token = try await auth.validAccessToken()
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.httpMethod = method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1

            switch status {
            case 200..<300:
                return (data, status)
            case 401 where attempt == 0:
                auth.invalidateAccessToken()
                continue
            case 429:
                let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After") ?? ""
                throw SpotifyError.rateLimited(retryAfter: TimeInterval(header) ?? 5)
            default:
                throw SpotifyError.http(status)
            }
        }
        throw SpotifyError.http(401)
    }
}

// MARK: - Web API response shapes

private struct CurrentlyPlayingResponse: Decodable {
    let progressMs: Int?
    let isPlaying: Bool
    let item: Item?
    let currentlyPlayingType: String?

    struct Item: Decodable {
        let id: String?
        let name: String
        let durationMs: Int
        let artists: [Artist]
        let album: Album?
    }

    struct Artist: Decodable { let name: String }
    struct Album: Decodable {
        let name: String
        let images: [Image]?
    }
    struct Image: Decodable { let url: String }
}
