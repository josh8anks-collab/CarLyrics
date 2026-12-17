import Foundation

/// A line as the widget sees it.
struct WidgetLine: Codable, Equatable {
    let time: TimeInterval
    let text: String
}

/// Everything the widget needs to show the whole song on its own, line by line,
/// even if iOS pauses the app mid-song. Written by the app, read by the widget.
struct WidgetLyricsSnapshot: Codable, Equatable {
    var trackTitle: String
    var artist: String
    var isPlaying: Bool
    /// Wall-clock time at which the song was at 0:00 (used while playing).
    var songStart: Date
    /// Song position (used while paused).
    var pausedPosition: TimeInterval
    var duration: TimeInterval
    /// Seconds to show lines early (global lead + per-song offset).
    var shift: TimeInterval
    /// Empty when there are no synced lyrics.
    var lines: [WidgetLine]
    /// Shown instead of lyrics when there are no synced lines.
    var message: String?

    /// True if the widget would show the same timeline (ignores tiny clock jitter).
    func sameTimeline(as other: WidgetLyricsSnapshot) -> Bool {
        trackTitle == other.trackTitle && artist == other.artist && isPlaying == other.isPlaying
            && lines == other.lines && message == other.message && abs(shift - other.shift) < 0.01
            && abs(songStart.timeIntervalSince(other.songStart)) < 0.75
            && abs(pausedPosition - other.pausedPosition) < 0.75
    }

    /// Index of the line showing at a song position, or nil before the first line.
    func lineIndex(at position: TimeInterval) -> Int? {
        var result: Int?
        for (index, line) in lines.enumerated() {
            if line.time <= position { result = index } else { break }
        }
        return result
    }
}

/// Shared storage between the app and the widget (needs the App Group entitlement).
enum SharedLyricsStore {
    static let widgetKind = "CarLyricsWidget"
    private static let key = "widgetSnapshot"

    /// The App Group this install can actually use. Sideloading tools often rename the group
    /// (e.g. add your Team ID), so we read the real name from the app's own provisioning profile
    /// and fall back to the name in Info.plist.
    static let appGroupID: String? = resolveAppGroupID()

    private static var defaults: UserDefaults? {
        guard let id = appGroupID else { return nil }
        return UserDefaults(suiteName: id)
    }

    private static func resolveAppGroupID() -> String? {
        var candidates = groupsFromEmbeddedProfile()
        if let declared = Bundle.main.object(forInfoDictionaryKey: "CarLyricsAppGroup") as? String {
            candidates.append(declared)
        }
        // Prefer our own group if several are listed, so the app and widget pick the same one.
        let ordered = candidates.filter { $0.lowercased().contains("carlyrics") } + candidates.sorted()
        for id in ordered where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil {
            return id
        }
        return nil
    }

    /// Reads "com.apple.security.application-groups" from embedded.mobileprovision.
    private static func groupsFromEmbeddedProfile() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>", range: start.upperBound..<text.endIndex),
              let plistData = String(text[start.lowerBound..<end.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups
    }

    /// False when the app was installed without the App Group (some free sideloading setups).
    static var isAvailable: Bool { defaults != nil }

    static func save(_ snapshot: WidgetLyricsSnapshot?) {
        guard let defaults else { return }
        if let snapshot, let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    static func load() -> WidgetLyricsSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetLyricsSnapshot.self, from: data)
    }
}
