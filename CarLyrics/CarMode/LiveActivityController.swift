import ActivityKit
import Foundation

/// Owns the Live Activity that shows the current lyric line on the Lock Screen,
/// Dynamic Island and the CarPlay Dashboard (iOS 26+).
@MainActor
final class LiveActivityController {
    typealias State = LyricsActivityAttributes.ContentState

    private var activity: Activity<LyricsActivityAttributes>?
    private var pending: State?
    private var lastSent: State?
    private var lastSentAt = Date.distantPast
    private var worker: Task<Void, Never>?

    /// Re-send unchanged content this often so the activity never looks stale while running.
    private let heartbeat: TimeInterval = 20
    private let staleAfter: TimeInterval = 45

    var areActivitiesEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    var isRunning: Bool {
        guard let activity else { return false }
        return activity.activityState == .active || activity.activityState == .stale
    }

    /// Must be called while the app is on screen (iOS rule for starting Live Activities).
    func start(with state: State) throws {
        Self.endLeftoverActivities()
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(staleAfter))
        activity = try Activity.request(
            attributes: LyricsActivityAttributes(sessionID: UUID().uuidString),
            content: content,
            pushType: nil
        )
        lastSent = state
        lastSentAt = Date()
    }

    /// Queues an update. Rapid updates are coalesced so only the newest line is sent.
    func submit(_ state: State) {
        guard activity != nil else { return }
        if state == lastSent, Date().timeIntervalSince(lastSentAt) < heartbeat { return }
        pending = state
        guard worker == nil else { return }
        worker = Task {
            while let next = self.pending {
                self.pending = nil
                await self.send(next)
            }
            self.worker = nil
        }
    }

    func end() async {
        pending = nil
        if let activity {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
        lastSent = nil
    }

    static func endLeftoverActivities() {
        for activity in Activity<LyricsActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func send(_ state: State) async {
        guard let activity, isRunning else {
            self.activity = nil
            return
        }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(staleAfter))
        await activity.update(content)
        lastSent = state
        lastSentAt = Date()
    }
}
