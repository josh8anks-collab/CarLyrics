import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject private var session: LyricsSession
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                if let message = session.statusMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.yellow)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.bottom, 6)
                }
                LyricsView()
                carModeBar
            }
            .background(
                LinearGradient(colors: [Color(red: 0.07, green: 0.20, blue: 0.12), .black],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            AsyncImage(url: session.track?.artworkURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.1))
                    .overlay(Image(systemName: "music.note").foregroundStyle(.secondary))
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 2) {
                Text(session.track?.title ?? "Nothing playing")
                    .font(.headline)
                    .lineLimit(1)
                Text(session.track?.artistLine ?? "Play something on Spotify")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if case .loaded(let result) = session.lyricsState {
                    sourceBadge(result)
                }
            }
            Spacer()
            if session.track != nil && !session.isPlaying {
                Image(systemName: "pause.fill").foregroundStyle(.secondary)
            }
        }
        .padding()
    }

    private func sourceBadge(_ result: LyricsResult) -> some View {
        let synced: Bool = { if case .synced = result.content { return true } else { return false } }()
        let match = result.confidence >= 0.85 ? "strong match" : (result.confidence >= 0.7 ? "good match" : "possible match")
        return Text("\(result.source) · \(synced ? "synced" : "not synced") · \(match)")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    private var carModeBar: some View {
        Button {
            session.isCarModeOn ? session.stopCarMode() : session.startCarMode()
        } label: {
            VStack(spacing: 2) {
                Text(session.isCarModeOn ? "Stop Car Mode" : "Start Car Mode")
                    .font(.headline)
                Text(session.isCarModeOn ? "Lyrics are showing on CarPlay" : "Shows lyrics on your CarPlay Dashboard")
                    .font(.caption)
                    .opacity(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
        .buttonStyle(.borderedProminent)
        .tint(session.isCarModeOn ? .red : .green)
        .padding()
    }
}

struct LyricsView: View {
    @EnvironmentObject private var session: LyricsSession

    var body: some View {
        switch session.lyricsState {
        case .idle:
            placeholder(session.track == nil ? "Play something on Spotify" : "")
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 12) {
                Text(message).multilineTextAlignment(.center)
                Button("Try again") { session.retryLyrics() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        case .loaded(let result):
            switch result.content {
            case .synced(let lines):
                SyncedLyricsList(lines: lines, activeIndex: session.activeIndex) { session.seek(to: $0) }
            case .plain(let lines):
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("These lyrics aren't time-synced.")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.title3.weight(.semibold))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                }
            case .instrumental:
                placeholder("Instrumental ♪")
            case .notFound:
                VStack(spacing: 12) {
                    Text("No lyrics found for this song.")
                    Button("Search again") { session.retryLyrics() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.title3)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Spotify-style scrolling lyrics: current line bright and centered, tap a line to jump to it.
struct SyncedLyricsList: View {
    let lines: [LyricLine]
    let activeIndex: Int?
    let onTap: (LyricLine) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(lines) { line in
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(color(for: line))
                            .scaleEffect(line.id == activeIndex ? 1.0 : 0.97, anchor: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { onTap(line) }
                            .id(line.id)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 220)
                .animation(.easeInOut(duration: 0.25), value: activeIndex)
            }
            .onChange(of: activeIndex) { _, index in
                guard let index else { return }
                withAnimation(.easeInOut(duration: 0.4)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
            .onAppear {
                if let activeIndex { proxy.scrollTo(activeIndex, anchor: .center) }
            }
        }
    }

    private func color(for line: LyricLine) -> Color {
        guard let activeIndex else { return .white.opacity(0.6) }
        if line.id == activeIndex { return .white }
        return line.id < activeIndex ? .white.opacity(0.35) : .white.opacity(0.6)
    }
}
