import Foundation

struct TrackInfo: Equatable, Sendable {
    let id: String
    let title: String
    let artists: [String]
    let album: String
    /// Seconds.
    let duration: TimeInterval
    let artworkURL: URL?

    var artistLine: String { artists.joined(separator: ", ") }
}

enum LyricsContent: Equatable, Codable, Sendable {
    case synced([LyricLine])
    case plain([String])
    case instrumental
    case notFound
}

struct LyricsResult: Equatable, Codable, Sendable {
    let content: LyricsContent
    let source: String
    /// 0...1, how sure we are these lyrics belong to this exact recording.
    let confidence: Double
    let savedAt: Date
}
