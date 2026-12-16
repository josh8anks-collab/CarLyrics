import ActivityKit
import Foundation

/// Data shared between the app and the Live Activity (which is what appears on CarPlay).
struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var currentLine: String
        var nextLine: String
        var trackTitle: String
        var artist: String
        var isPaused: Bool
    }

    var sessionID: String
}
