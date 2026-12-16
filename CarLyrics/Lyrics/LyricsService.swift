import CryptoKit
import Foundation

enum LyricsError: LocalizedError {
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .http(let code): return "Lyrics service returned an error (\(code))."
        }
    }
}

/// One row from the LRCLIB API (https://lrclib.net/docs).
struct LRCLIBTrack: Decodable {
    let id: Int
    let trackName: String
    let artistName: String
    let albumName: String?
    let duration: Double?
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?

    var hasSynced: Bool { !(syncedLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var hasPlain: Bool { !(plainLyrics ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var candidate: LyricsCandidate { LyricsCandidate(trackName: trackName, artistName: artistName, duration: duration) }
}

/// Finds time-synced lyrics for a Spotify track. Source: LRCLIB (free, no API key).
actor LyricsService {
    private let session: URLSession
    private let cache = LyricsCache()
    private let decoder = JSONDecoder()
    private let userAgent = "CarLyrics/1.0 (personal iOS app)"

    init(session: URLSession = .shared) {
        self.session = session
    }

    func lyrics(for track: TrackInfo) async throws -> LyricsResult {
        if let cached = cache.load(key: track.id) { return cached }
        let result = try await fetch(track)
        cache.save(result, key: track.id)
        return result
    }

    func clearCache() {
        cache.clear()
    }

    // MARK: - Lookup strategy

    private func fetch(_ track: TrackInfo) async throws -> LyricsResult {
        let cleaned = TitleNormalizer.cleanTitle(track.title)
        let firstArtist = track.artists.first ?? ""
        var best: (track: LRCLIBTrack, score: Double, rank: Double)?

        func consider(_ candidate: LRCLIBTrack?) {
            guard let candidate,
                  candidate.hasSynced || candidate.hasPlain || candidate.instrumental == true,
                  let score = LyricsMatcher.score(candidate.candidate, title: track.title,
                                                  artists: track.artists, duration: track.duration)
            else { return }
            // Synced lyrics always beat plain lyrics; then the better match wins.
            let rank = score + (candidate.hasSynced ? 1 : 0)
            if best == nil || rank > best!.rank { best = (candidate, score, rank) }
        }

        // 1. Exact lookup by title + artist + album + duration (most accurate).
        consider(try await getExact(title: track.title, track: track))
        if best?.track.hasSynced != true, cleaned != track.title {
            consider(try await getExact(title: cleaned, track: track))
        }
        // 2. Search by title + artist and pick the best match with the right length.
        if best?.track.hasSynced != true {
            for item in try await search(["track_name": cleaned, "artist_name": firstArtist]) { consider(item) }
        }
        // 3. Loose search as a last resort (still filtered by song length).
        if best == nil {
            for item in try await search(["q": "\(cleaned) \(firstArtist)"]) { consider(item) }
        }

        guard let best else {
            return LyricsResult(content: .notFound, source: "LRCLIB", confidence: 0, savedAt: Date())
        }
        let confidence = min(1, max(0, best.score))

        if best.track.instrumental == true && !best.track.hasSynced && !best.track.hasPlain {
            return LyricsResult(content: .instrumental, source: "LRCLIB", confidence: confidence, savedAt: Date())
        }
        if best.track.hasSynced {
            let lines = LRCParser.parse(best.track.syncedLyrics ?? "")
            if !lines.isEmpty {
                return LyricsResult(content: .synced(lines), source: "LRCLIB", confidence: confidence, savedAt: Date())
            }
        }
        if best.track.hasPlain {
            let lines = (best.track.plainLyrics ?? "").components(separatedBy: .newlines)
            return LyricsResult(content: .plain(lines), source: "LRCLIB", confidence: confidence, savedAt: Date())
        }
        return LyricsResult(content: .notFound, source: "LRCLIB", confidence: 0, savedAt: Date())
    }

    // MARK: - LRCLIB API

    private func getExact(title: String, track: TrackInfo) async throws -> LRCLIBTrack? {
        let (data, status) = try await request(path: "/api/get", query: [
            "track_name": title,
            "artist_name": track.artists.first ?? "",
            "album_name": track.album,
            "duration": String(Int(track.duration.rounded())),
        ])
        if status == 404 { return nil }
        guard (200..<300).contains(status) else { throw LyricsError.http(status) }
        return try? decoder.decode(LRCLIBTrack.self, from: data)
    }

    private func search(_ query: [String: String]) async throws -> [LRCLIBTrack] {
        let (data, status) = try await request(path: "/api/search", query: query)
        if status == 404 { return [] }
        guard (200..<300).contains(status) else { throw LyricsError.http(status) }
        return (try? decoder.decode([LRCLIBTrack].self, from: data)) ?? []
    }

    private func request(path: String, query: [String: String]) async throws -> (Data, Int) {
        var components = URLComponents(string: "https://lrclib.net")!
        components.path = path
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" unescaped, which servers read as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")

        var request = URLRequest(url: components.url!, timeoutInterval: 12)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? -1)
    }
}

/// Saves lyrics on disk so repeat plays load instantly and work with poor signal.
struct LyricsCache {
    private let directory: URL

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func load(key: String) -> LyricsResult? {
        guard let data = try? Data(contentsOf: fileURL(for: key)),
              let result = try? JSONDecoder().decode(LyricsResult.self, from: data) else { return nil }
        // Re-check songs with no lyrics once a day, in case someone has added them.
        if case .notFound = result.content, Date().timeIntervalSince(result.savedAt) > 86_400 { return nil }
        return result
    }

    func save(_ result: LyricsResult, key: String) {
        guard let data = try? JSONEncoder().encode(result) else { return }
        try? data.write(to: fileURL(for: key), options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func fileURL(for key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(hash + ".json")
    }
}
