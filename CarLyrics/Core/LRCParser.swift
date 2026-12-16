import Foundation

struct LyricLine: Equatable, Identifiable, Codable, Sendable {
    let id: Int
    /// Seconds from the start of the song.
    let time: TimeInterval
    /// Empty text means an instrumental gap (shown as ♪).
    let text: String
}

/// Parses LRC-format synced lyrics, e.g. "[00:12.50]First line".
/// Supports multiple timestamps per line, [offset:±ms], and strips
/// word-level "enhanced LRC" tags like <00:12.80>.
enum LRCParser {
    static func parse(_ lrc: String) -> [LyricLine] {
        var offset: TimeInterval = 0
        var entries: [(time: TimeInterval, text: String)] = []

        for rawLine in lrc.components(separatedBy: .newlines) {
            var rest = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []

            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = parseTimestamp(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:") {
                    let value = tag.dropFirst("offset:".count).trimmingCharacters(in: .whitespaces)
                    if let ms = Double(value) { offset = ms / 1000 }
                }
                rest = rest[rest.index(after: close)...]
            }

            guard !times.isEmpty else { continue }
            let text = stripWordTimestamps(String(rest)).trimmingCharacters(in: .whitespaces)
            for time in times { entries.append((time, text)) }
        }

        // Stable sort by time (lines with several timestamps get spread out in order).
        let sorted = entries.enumerated().sorted { a, b in
            a.element.time == b.element.time ? a.offset < b.offset : a.element.time < b.element.time
        }
        // LRC spec: a positive offset makes lyrics appear sooner.
        return sorted.enumerated().map { index, entry in
            LyricLine(id: index, time: max(0, entry.element.time - offset), text: entry.element.text)
        }
    }

    /// Parses "mm:ss", "mm:ss.xx", "mm:ss.xxx" or "mm:ss:xx". Returns nil for anything else.
    static func parseTimestamp<S: StringProtocol>(_ tag: S) -> TimeInterval? {
        let parts = String(tag).split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3,
              !parts[0].isEmpty, parts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
              let minutes = Int(parts[0]) else { return nil }

        var secondsString = parts[1]
        var fractionString = parts.count == 3 ? parts[2] : ""
        if parts.count == 2, let dot = secondsString.firstIndex(of: ".") {
            fractionString = String(secondsString[secondsString.index(after: dot)...])
            secondsString = String(secondsString[..<dot])
        }

        guard !secondsString.isEmpty, secondsString.allSatisfy({ $0.isASCII && $0.isNumber }),
              let seconds = Int(secondsString), seconds < 60 else { return nil }

        var fraction: TimeInterval = 0
        if !fractionString.isEmpty {
            guard fractionString.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Int(fractionString) else { return nil }
            fraction = TimeInterval(value) / pow(10, TimeInterval(fractionString.count))
        }
        return TimeInterval(minutes * 60 + seconds) + fraction
    }

    /// Removes enhanced-LRC word tags like "<00:12.80>" but keeps other angle-bracket text.
    static func stripWordTimestamps(_ text: String) -> String {
        var result = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "<") {
            result.append(contentsOf: rest[..<open])
            guard let close = rest[open...].firstIndex(of: ">") else {
                result.append(contentsOf: rest[open...])
                return result
            }
            let inner = rest[rest.index(after: open)..<close]
            if parseTimestamp(inner) == nil { result.append(contentsOf: rest[open...close]) }
            rest = rest[rest.index(after: close)...]
        }
        result.append(contentsOf: rest)
        while result.contains("  ") { result = result.replacingOccurrences(of: "  ", with: " ") }
        return result
    }
}

enum LyricsTimeline {
    /// Index of the last line whose start time is <= position, or nil before the first line.
    static func activeIndex(in lines: [LyricLine], at position: TimeInterval) -> Int? {
        var low = 0
        var high = lines.count - 1
        var result: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= position {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }
}
