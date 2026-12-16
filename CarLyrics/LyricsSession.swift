import ActivityKit
import Foundation
import WidgetKit

/// The heart of the app: polls Spotify, loads lyrics, keeps the estimated
/// song position, picks the active line, and drives the Live Activity.
@MainActor
final class LyricsSession: ObservableObject {
    enum LyricsState: Equatable {
        case idle
        case loading
        case loaded(LyricsResult)
        case failed(String)
    }

    @Published private(set) var track: TrackInfo?
    @Published private(set) var lyricsState: LyricsState = .idle
    @Published private(set) var activeIndex: Int?
    @Published private(set) var isPlaying = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var isCarModeOn = false
    /// Per-song timing nudge in seconds. Positive = show lyrics earlier.
    @Published var trackOffset: TimeInterval = 0 {
        didSet { saveOffset() }
    }

    private let auth: SpotifyAuth
    private let spotify: SpotifyClient
    private let lyricsService = LyricsService()
    private let liveActivity = LiveActivityController()
    private let backgroundKeeper = BackgroundKeeper()

    private var clock = PlaybackClock()
    private var pollTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var nextPollAt = Date.distantPast
    private var isLoadingOffset = false
    private var lastWidgetSnapshot: WidgetLyricsSnapshot?

    init(auth: SpotifyAuth) {
        self.auth = auth
        self.spotify = SpotifyClient(auth: auth)
        LiveActivityController.endLeftoverActivities()
    }

    // MARK: Settings

    /// Global "show lyrics slightly early" lead, like Spotify does.
    private var lead: TimeInterval {
        UserDefaults.standard.object(forKey: "lyricsLead") as? Double ?? 0.15
    }

    private var keepAliveInBackground: Bool {
        UserDefaults.standard.object(forKey: "keepAliveInBackground") as? Bool ?? true
    }

    // MARK: Lifecycle

    func start() {
        if pollTask == nil { pollNow() }
        if tickTask == nil {
            tickTask = Task { [weak self] in
                while !Task.isCancelled {
                    self?.tick()
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            }
        }
    }

    func stop() {
        pollTask?.cancel(); pollTask = nil
        tickTask?.cancel(); tickTask = nil
        lyricsTask?.cancel(); lyricsTask = nil
        stopCarMode()
        track = nil
        lyricsState = .idle
        activeIndex = nil
        isPlaying = false
        updateWidget()
    }

    /// Polls Spotify right away (e.g. when the app comes back on screen or after a seek).
    func pollNow() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollOnce()
                let delay = max(0.5, self.nextPollAt.timeIntervalSinceNow)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
    }

    // MARK: Car Mode

    func startCarMode() {
        guard liveActivity.areActivitiesEnabled else {
            statusMessage = "Live Activities are turned off for CarLyrics. Turn them on in Settings > CarLyrics."
            return
        }
        do {
            try liveActivity.start(with: makeActivityState())
            isCarModeOn = true
            statusMessage = nil
            if keepAliveInBackground { backgroundKeeper.start() }
        } catch {
            statusMessage = "Couldn't start Car Mode: \(error.localizedDescription)"
        }
    }

    func stopCarMode() {
        isCarModeOn = false
        backgroundKeeper.stop()
        Task { await liveActivity.end() }
    }

    // MARK: Actions

    func seek(to line: LyricLine) {
        let target = max(0, line.time)
        clock.sync(reportedPosition: target, isPlaying: isPlaying, at: Date())
        tick()
        Task {
            do {
                try await spotify.seek(to: target)
                try? await Task.sleep(nanoseconds: 800_000_000)
                pollNow()
            } catch {
                statusMessage = "Couldn't jump to that line: \(error.localizedDescription)"
            }
        }
    }

    func retryLyrics() {
        guard let track else { return }
        loadLyrics(for: track)
    }

    func clearCache() {
        Task {
            await lyricsService.clearCache()
            retryLyrics()
        }
    }

    // MARK: Polling

    private func pollOnce() async {
        let now = Date()
        do {
            let state = try await spotify.currentPlayback()
            if statusMessage?.hasPrefix("Couldn't") != true { statusMessage = nil }
            apply(state)

            var interval: TimeInterval = isPlaying ? 4 : 10
            if isPlaying, let track {
                // Check again right after the song should end, so the next song's lyrics start on time.
                let remaining = track.duration - clock.position(at: Date())
                if remaining < interval { interval = max(0.5, remaining + 0.4) }
            }
            nextPollAt = now.addingTimeInterval(interval)
        } catch SpotifyError.rateLimited(let retryAfter) {
            statusMessage = SpotifyError.rateLimited(retryAfter: retryAfter).localizedDescription
            nextPollAt = now.addingTimeInterval(retryAfter + 1)
        } catch AuthError.notSignedIn {
            stop()
            return
        } catch {
            statusMessage = error.localizedDescription
            nextPollAt = now.addingTimeInterval(8)
        }

        if isCarModeOn && !liveActivity.isRunning {
            isCarModeOn = false
            backgroundKeeper.stop()
            statusMessage = "Car Mode ended (iOS stops Live Activities after 8 hours, or it was dismissed). Tap Start Car Mode to turn it back on."
        }
        pushToLiveActivity()
    }

    private func apply(_ state: PlaybackState?) {
        guard let state, let newTrack = state.track else {
            if track != nil {
                track = nil
                lyricsTask?.cancel()
                lyricsState = .idle
                activeIndex = nil
            }
            isPlaying = false
            updateWidget()
            return
        }

        if newTrack.id != track?.id {
            track = newTrack
            activeIndex = nil
            clock = PlaybackClock()
            loadOffset(for: newTrack.id)
            loadLyrics(for: newTrack)
        }
        clock.sync(reportedPosition: state.progress, isPlaying: state.isPlaying, at: state.capturedAt)
        isPlaying = state.isPlaying
        tick()
        updateWidget()
    }

    private func loadLyrics(for track: TrackInfo) {
        lyricsTask?.cancel()
        lyricsState = .loading
        lyricsTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.lyricsService.lyrics(for: track)
                // Ignore late answers for a song that's no longer playing.
                guard !Task.isCancelled, self.track?.id == track.id else { return }
                self.lyricsState = .loaded(result)
            } catch {
                guard !Task.isCancelled, self.track?.id == track.id else { return }
                self.lyricsState = .failed("Couldn't load lyrics. Check your connection and try again.")
            }
            self.activeIndex = nil
            self.tick()
            self.pushToLiveActivity()
            self.updateWidget()
        }
    }

    // MARK: Widget (CarPlay Dashboard / Home Screen)

    /// Hands the widget the whole song's timing. Only reloads the widget when something
    /// actually changed (new song, pause/play, seek, timing nudge), because iOS limits reloads.
    private func updateWidget() {
        guard SharedLyricsStore.isAvailable else { return }

        var snapshot: WidgetLyricsSnapshot?
        if let track {
            let now = Date()
            let position = clock.position(at: now)
            var lines: [WidgetLine] = []
            var message: String?
            if case .loaded(let result) = lyricsState, case .synced(let synced) = result.content {
                lines = synced.map { WidgetLine(time: $0.time, text: $0.text) }
            } else {
                message = carLines().current
            }
            snapshot = WidgetLyricsSnapshot(
                trackTitle: track.title,
                artist: track.artistLine,
                isPlaying: isPlaying,
                songStart: now.addingTimeInterval(-position),
                pausedPosition: position,
                duration: track.duration,
                shift: lead + trackOffset,
                lines: lines,
                message: message
            )
        }

        if let snapshot, let last = lastWidgetSnapshot, snapshot.sameTimeline(as: last) { return }
        if snapshot == nil && lastWidgetSnapshot == nil { return }
        lastWidgetSnapshot = snapshot
        SharedLyricsStore.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: SharedLyricsStore.widgetKind)
    }

    // MARK: Display

    private func tick() {
        guard case .loaded(let result) = lyricsState, case .synced(let lines) = result.content else { return }
        let position = clock.position(at: Date()) + lead + trackOffset
        let index = LyricsTimeline.activeIndex(in: lines, at: position)
        if index != activeIndex {
            activeIndex = index
            pushToLiveActivity()
        }
    }

    private func pushToLiveActivity() {
        guard isCarModeOn else { return }
        liveActivity.submit(makeActivityState())
    }

    /// The two lines shown on CarPlay.
    func carLines() -> (current: String, next: String) {
        guard track != nil else { return ("Waiting for Spotify…", "Play a song on Spotify") }
        switch lyricsState {
        case .idle, .loading:
            return ("Loading lyrics…", "")
        case .failed:
            return ("Lyrics unavailable", "")
        case .loaded(let result):
            switch result.content {
            case .synced(let lines):
                guard let index = activeIndex else {
                    return ("♪", lines.first.map { $0.text } ?? "")
                }
                let current = lines[index].text.isEmpty ? "♪" : lines[index].text
                let next = index + 1 < lines.count ? lines[index + 1].text : ""
                return (current, next)
            case .plain:
                return ("Synced lyrics aren't available for this song", "")
            case .instrumental:
                return ("Instrumental", "")
            case .notFound:
                return ("No lyrics found for this song", "")
            }
        }
    }

    private func makeActivityState() -> LyricsActivityAttributes.ContentState {
        let lines = carLines()
        return LyricsActivityAttributes.ContentState(
            currentLine: lines.current,
            nextLine: lines.next,
            trackTitle: track?.title ?? "CarLyrics",
            artist: track?.artistLine ?? "",
            isPaused: track != nil && !isPlaying
        )
    }

    // MARK: Per-song offsets

    private func loadOffset(for trackID: String) {
        let offsets = UserDefaults.standard.dictionary(forKey: "trackOffsets") as? [String: Double] ?? [:]
        isLoadingOffset = true
        trackOffset = offsets[trackID] ?? 0
        isLoadingOffset = false
    }

    private func saveOffset() {
        guard !isLoadingOffset, let id = track?.id else { return }
        var offsets = UserDefaults.standard.dictionary(forKey: "trackOffsets") as? [String: Double] ?? [:]
        offsets[id] = abs(trackOffset) < 0.001 ? nil : trackOffset
        UserDefaults.standard.set(offsets, forKey: "trackOffsets")
        tick()
        updateWidget()
    }
}
