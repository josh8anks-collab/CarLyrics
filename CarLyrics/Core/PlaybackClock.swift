import Foundation

/// Estimates the song position between Spotify updates, the same way a
/// lyrics view stays smooth even though the server only reports position occasionally.
struct PlaybackClock: Equatable {
    private(set) var anchorPosition: TimeInterval
    private(set) var anchorDate: Date
    private(set) var isPlaying: Bool
    /// Differences smaller than this are treated as network jitter and ignored,
    /// so lines don't flicker back and forth.
    let jitterTolerance: TimeInterval

    init(jitterTolerance: TimeInterval = 0.35) {
        self.anchorPosition = 0
        self.anchorDate = .distantPast
        self.isPlaying = false
        self.jitterTolerance = jitterTolerance
    }

    func position(at now: Date) -> TimeInterval {
        guard isPlaying else { return anchorPosition }
        return anchorPosition + max(0, now.timeIntervalSince(anchorDate))
    }

    /// Feeds in a reported position. Returns true if the clock was re-anchored.
    @discardableResult
    mutating func sync(reportedPosition: TimeInterval, isPlaying playing: Bool, at date: Date) -> Bool {
        if playing && isPlaying {
            let predicted = position(at: date)
            if abs(predicted - reportedPosition) < jitterTolerance { return false }
        }
        anchorPosition = max(0, reportedPosition)
        anchorDate = date
        isPlaying = playing
        return true
    }
}
