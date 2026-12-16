import XCTest
@testable import CarLyrics

final class LRCParserTests: XCTestCase {
    func testParsesBasicLinesAndSkipsMetadata() {
        let lines = LRCParser.parse("[ar:Someone]\n[ti:Song]\n[00:12.50]First line\n[00:17.20]Second line\n")
        XCTAssertEqual(lines.map(\.text), ["First line", "Second line"])
        XCTAssertEqual(lines[0].time, 12.5, accuracy: 0.0001)
        XCTAssertEqual(lines[1].time, 17.2, accuracy: 0.0001)
        XCTAssertEqual(lines.map(\.id), [0, 1])
    }

    func testMultipleTimestampsAreSortedByTime() {
        let lines = LRCParser.parse("[00:30.00][00:10.00]Chorus\n[00:20.00]Verse")
        XCTAssertEqual(lines.map(\.text), ["Chorus", "Verse", "Chorus"])
        XCTAssertEqual(lines.map(\.time), [10, 20, 30])
    }

    func testFractionFormats() {
        let lines = LRCParser.parse("[01:02.345]A\n[01:03:50]B\n[01:04]C\n[01:05.5]D")
        XCTAssertEqual(lines[0].time, 62.345, accuracy: 0.0001)
        XCTAssertEqual(lines[1].time, 63.5, accuracy: 0.0001)
        XCTAssertEqual(lines[2].time, 64, accuracy: 0.0001)
        XCTAssertEqual(lines[3].time, 65.5, accuracy: 0.0001)
    }

    func testStripsWordLevelTimestamps() {
        let lines = LRCParser.parse("[00:01.00]<00:01.00>Hello <00:01.50>world <3")
        XCTAssertEqual(lines.first?.text, "Hello world <3")
    }

    func testOffsetTagShiftsLinesEarlier() {
        let lines = LRCParser.parse("[offset:+500]\n[00:10.00]Line")
        XCTAssertEqual(lines.first?.time ?? -1, 9.5, accuracy: 0.0001)
    }

    func testEmptyLinesAreKeptAsGaps() {
        let lines = LRCParser.parse("[00:05.00]Words\n[00:09.00]\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[1].text, "")
    }

    func testIgnoresNonLyricText() {
        XCTAssertTrue(LRCParser.parse("hello\n[length:03:20]\n[xx:yy.zz]nope").isEmpty)
    }
}

final class LyricsTimelineTests: XCTestCase {
    private let lines = [
        LyricLine(id: 0, time: 5, text: "a"),
        LyricLine(id: 1, time: 10, text: "b"),
        LyricLine(id: 2, time: 15, text: "c"),
    ]

    func testBeforeFirstLine() {
        XCTAssertNil(LyricsTimeline.activeIndex(in: lines, at: 4.99))
    }

    func testExactBoundaryAndBetween() {
        XCTAssertEqual(LyricsTimeline.activeIndex(in: lines, at: 10), 1)
        XCTAssertEqual(LyricsTimeline.activeIndex(in: lines, at: 14.9), 1)
    }

    func testAfterLastLine() {
        XCTAssertEqual(LyricsTimeline.activeIndex(in: lines, at: 400), 2)
    }

    func testEmpty() {
        XCTAssertNil(LyricsTimeline.activeIndex(in: [], at: 10))
    }
}

final class PlaybackClockTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testAdvancesWhilePlaying() {
        var clock = PlaybackClock()
        clock.sync(reportedPosition: 10, isPlaying: true, at: t0)
        XCTAssertEqual(clock.position(at: t0.addingTimeInterval(2.5)), 12.5, accuracy: 0.0001)
    }

    func testFrozenWhilePaused() {
        var clock = PlaybackClock()
        clock.sync(reportedPosition: 10, isPlaying: false, at: t0)
        XCTAssertEqual(clock.position(at: t0.addingTimeInterval(30)), 10, accuracy: 0.0001)
    }

    func testIgnoresSmallJitter() {
        var clock = PlaybackClock()
        clock.sync(reportedPosition: 10, isPlaying: true, at: t0)
        let reanchored = clock.sync(reportedPosition: 12.2, isPlaying: true, at: t0.addingTimeInterval(2))
        XCTAssertFalse(reanchored)
        XCTAssertEqual(clock.position(at: t0.addingTimeInterval(2)), 12, accuracy: 0.0001)
    }

    func testSeekReanchors() {
        var clock = PlaybackClock()
        clock.sync(reportedPosition: 10, isPlaying: true, at: t0)
        XCTAssertTrue(clock.sync(reportedPosition: 60, isPlaying: true, at: t0.addingTimeInterval(1)))
        XCTAssertEqual(clock.position(at: t0.addingTimeInterval(2)), 61, accuracy: 0.0001)
    }

    func testPauseThenResume() {
        var clock = PlaybackClock()
        clock.sync(reportedPosition: 10, isPlaying: true, at: t0)
        clock.sync(reportedPosition: 15, isPlaying: false, at: t0.addingTimeInterval(5))
        XCTAssertEqual(clock.position(at: t0.addingTimeInterval(60)), 15, accuracy: 0.0001)
        clock.sync(reportedPosition: 15, isPlaying: true, at: t0.addingTimeInterval(60))
        XCTAssertEqual(clock.position(at: t0.addingTimeInterval(61)), 16, accuracy: 0.0001)
    }
}

final class MatchingTests: XCTestCase {
    func testCleanTitle() {
        XCTAssertEqual(TitleNormalizer.cleanTitle("Bohemian Rhapsody - Remastered 2011"), "Bohemian Rhapsody")
        XCTAssertEqual(TitleNormalizer.cleanTitle("Stay (with Justin Bieber)"), "Stay")
        XCTAssertEqual(TitleNormalizer.cleanTitle("Song [feat. Someone]"), "Song")
        XCTAssertEqual(TitleNormalizer.cleanTitle("Song - Part 2"), "Song - Part 2")
        XCTAssertEqual(TitleNormalizer.cleanTitle("Stayin' Alive"), "Stayin' Alive")
    }

    func testNormalize() {
        XCTAssertEqual(TitleNormalizer.normalize("Beyoncé – Halo!"), "beyonce halo")
    }

    func testMatchAcceptsSameSong() {
        let candidate = LyricsCandidate(trackName: "Bohemian Rhapsody", artistName: "Queen", duration: 354)
        let score = LyricsMatcher.score(candidate, title: "Bohemian Rhapsody - Remastered 2011",
                                        artists: ["Queen"], duration: 354.32)
        XCTAssertNotNil(score)
        XCTAssertGreaterThan(score ?? 0, 0.9)
    }

    func testMatchRejectsDifferentLength() {
        let candidate = LyricsCandidate(trackName: "Bohemian Rhapsody", artistName: "Queen", duration: 360)
        XCTAssertNil(LyricsMatcher.score(candidate, title: "Bohemian Rhapsody", artists: ["Queen"], duration: 354))
    }

    func testMatchRejectsDifferentArtist() {
        let candidate = LyricsCandidate(trackName: "Halo", artistName: "Starset", duration: 260)
        XCTAssertNil(LyricsMatcher.score(candidate, title: "Halo", artists: ["Beyoncé"], duration: 260))
    }

    func testPKCEMatchesRFC7636Example() {
        XCTAssertEqual(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }
}
