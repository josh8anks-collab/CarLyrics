import ActivityKit
import SwiftUI
import WidgetKit

@main
struct CarLyricsWidgetBundle: WidgetBundle {
    var body: some Widget {
        LyricsLiveActivity()
        LyricsWidget()
    }
}

/// The Live Activity. CarPlay (iOS 26+) and Apple Watch use the `.small` layout;
/// the Lock Screen uses the regular one.
struct LyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            LyricsActivityContentView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "music.note").foregroundStyle(.green)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.trackTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.currentLine)
                            .font(.headline)
                            .lineLimit(2)
                        if !context.state.nextLine.isEmpty {
                            Text(context.state.nextLine)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "music.note").foregroundStyle(.green)
            } compactTrailing: {
                Text(context.state.currentLine)
                    .font(.caption2)
                    .lineLimit(1)
                    .frame(maxWidth: 70)
            } minimal: {
                Image(systemName: "music.note").foregroundStyle(.green)
            }
        }
        .supplementalActivityFamilies([.small])
    }
}

struct LyricsActivityContentView: View {
    @Environment(\.activityFamily) private var family
    let state: LyricsActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        switch family {
        case .small:
            carPlayLayout
        default:
            lockScreenLayout
        }
    }

    private var currentText: String {
        isStale ? "Lyrics paused. Open CarLyrics on your phone to resume." : state.currentLine
    }

    /// Glanceable: one big line, one small line. No scrolling text while driving.
    private var carPlayLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(currentText)
                .font(.system(.title3, weight: .bold))
                .lineLimit(3)
                .minimumScaleFactor(0.6)
            if !isStale && !state.nextLine.isEmpty {
                Text(state.nextLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var lockScreenLayout: some View {
        VStack(alignment: .leading, spacing: 6) {
            footer
            Text(currentText)
                .font(.title3.weight(.bold))
                .lineLimit(2)
            if !isStale && !state.nextLine.isEmpty {
                Text(state.nextLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Image(systemName: state.isPaused ? "pause.fill" : "music.note")
            Text(state.artist.isEmpty ? state.trackTitle : "\(state.trackTitle) · \(state.artist)")
                .lineLimit(1)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}
