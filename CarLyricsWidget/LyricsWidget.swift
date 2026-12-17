import SwiftUI
import WidgetKit

/// A regular widget you can add to the CarPlay Dashboard (iOS 26+) and the Home Screen.
/// The trick (same idea the "Dynamic Lyrics" apps use): when a song starts, the app hands
/// the widget the whole song's timed lyrics, and the widget schedules one timeline entry per
/// line. iOS then swaps lines at the right times by itself, without the app running.
struct LyricsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedLyricsStore.widgetKind, provider: LyricsTimelineProvider()) { entry in
            LyricsWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("Live Lyrics")
        .description("The current lyric line from Spotify. Add it to your CarPlay Dashboard.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LyricsEntry: TimelineEntry {
    let date: Date
    let current: String
    let next: String
    let title: String
    let artist: String
    let isPaused: Bool
}

struct LyricsTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricsEntry {
        LyricsEntry(date: Date(), current: "Lyrics show up here", next: "while Spotify plays",
                    title: "CarLyrics", artist: "", isPaused: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (LyricsEntry) -> Void) {
        completion(Self.entries(for: SharedLyricsStore.load(), from: Date()).first ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricsEntry>) -> Void) {
        let snapshot = SharedLyricsStore.load()
        let entries = Self.entries(for: snapshot, from: Date())
        let policy: TimelineReloadPolicy
        if let snapshot, snapshot.isPlaying {
            policy = .after(snapshot.songStart.addingTimeInterval(snapshot.duration + 10))
        } else {
            policy = .never // The app reloads the widget when playback changes.
        }
        completion(Timeline(entries: entries, policy: policy))
    }

    static func entries(for snapshot: WidgetLyricsSnapshot?, from now: Date) -> [LyricsEntry] {
        guard let snapshot else {
                        if !SharedLyricsStore.isAvailable {
                return [LyricsEntry(date: now, current: "Widget not linked", next: "Use Car Mode in the app",
                                    title: "CarLyrics", artist: "", isPaused: false)]
            }
            return [LyricsEntry(date: now, current: "Open CarLyrics", next: "and play something on Spotify",
                                title: "CarLyrics", artist: "", isPaused: false)]
        }

        func entry(_ date: Date, _ index: Int?, paused: Bool = false) -> LyricsEntry {
            let lines = snapshot.lines
            let current: String
            let next: String
            if let index {
                current = lines[index].text.isEmpty ? "♪" : lines[index].text
                next = index + 1 < lines.count ? lines[index + 1].text : ""
            } else {
                current = "♪"
                next = lines.first?.text ?? ""
            }
            return LyricsEntry(date: date, current: current, next: next, title: snapshot.trackTitle,
                               artist: snapshot.artist, isPaused: paused)
        }

        guard !snapshot.lines.isEmpty else {
            return [LyricsEntry(date: now, current: snapshot.message ?? "No synced lyrics for this song", next: "",
                                title: snapshot.trackTitle, artist: snapshot.artist, isPaused: !snapshot.isPlaying)]
        }

        if !snapshot.isPlaying {
            return [entry(now, snapshot.lineIndex(at: snapshot.pausedPosition + snapshot.shift), paused: true)]
        }

        // Playing: show the current line now, then one entry per upcoming line.
        let position = now.timeIntervalSince(snapshot.songStart) + snapshot.shift
        let currentIndex = snapshot.lineIndex(at: position)
        var result = [entry(now, currentIndex)]
        var lastDate = now
        let firstUpcoming = (currentIndex ?? -1) + 1
        for index in firstUpcoming..<snapshot.lines.count {
            let date = snapshot.songStart.addingTimeInterval(snapshot.lines[index].time - snapshot.shift)
            guard date > lastDate else { continue }
            result.append(entry(date, index))
            lastDate = date
        }
        let songEnd = snapshot.songStart.addingTimeInterval(snapshot.duration)
        if songEnd > lastDate {
            result.append(LyricsEntry(date: songEnd, current: "♪", next: "", title: snapshot.trackTitle,
                                      artist: snapshot.artist, isPaused: false))
        }
        return result
    }
}

struct LyricsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LyricsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.current)
                .font(.system(family == .systemSmall ? .headline : .title3, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(family == .systemSmall ? 4 : 3)
                .minimumScaleFactor(0.6)
            if !entry.next.isEmpty {
                Text(entry.next)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: entry.isPaused ? "pause.fill" : "music.note")
                Text(entry.title).lineLimit(1)
            }
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
