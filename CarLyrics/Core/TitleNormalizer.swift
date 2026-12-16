import Foundation

/// Cleans up Spotify titles ("Song - Remastered 2011", "Song (feat. X)") and compares strings,
/// so lyrics lookups find the right song.
enum TitleNormalizer {
    private static let noiseWords: Set<String> = [
        "feat", "ft", "featuring", "with", "remaster", "remastered", "live", "version",
        "edit", "mono", "stereo", "deluxe", "bonus", "single", "radio", "explicit", "clean",
        "acoustic", "demo", "remix", "from", "soundtrack", "anniversary", "instrumental",
    ]

    static func cleanTitle(_ title: String) -> String {
        var result = removeNoisyBrackets(title, open: "(", close: ")")
        result = removeNoisyBrackets(result, open: "[", close: "]")
        if let range = result.range(of: " - ") {
            let suffixTokens = tokens(String(result[range.upperBound...]))
            if !suffixTokens.isDisjoint(with: noiseWords) {
                result = String(result[..<range.lowerBound])
            }
        }
        while result.contains("  ") { result = result.replacingOccurrences(of: "  ", with: " ") }
        let cleaned = result.trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? title : cleaned
    }

    private static func removeNoisyBrackets(_ text: String, open: Character, close: Character) -> String {
        var result = ""
        var rest = Substring(text)
        while let o = rest.firstIndex(of: open), let c = rest[o...].firstIndex(of: close) {
            result.append(contentsOf: rest[..<o])
            let inner = String(rest[rest.index(after: o)..<c])
            if tokens(inner).isDisjoint(with: noiseWords) {
                result.append(contentsOf: rest[o...c])
            }
            rest = rest[rest.index(after: c)...]
        }
        result.append(contentsOf: rest)
        return result
    }

    /// Lowercase, no accents, letters and digits only, single spaces.
    static func normalize(_ text: String) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
        let mapped = String(folded.map { $0.isLetter || $0.isNumber ? $0 : " " })
        return mapped.split(separator: " ").joined(separator: " ")
    }

    static func tokens(_ text: String) -> Set<String> {
        Set(normalize(text).split(separator: " ").map(String.init))
    }

    /// 1 = same, 0.85 = one contains the other, otherwise word overlap (0...1).
    static func similarity(_ a: String, _ b: String) -> Double {
        let na = normalize(a), nb = normalize(b)
        guard !na.isEmpty, !nb.isEmpty else { return 0 }
        if na == nb { return 1 }
        if na.contains(nb) || nb.contains(na) { return 0.85 }
        let ta = tokens(a), tb = tokens(b)
        let union = ta.union(tb).count
        return union == 0 ? 0 : Double(ta.intersection(tb).count) / Double(union)
    }
}

struct LyricsCandidate {
    let trackName: String
    let artistName: String
    let duration: TimeInterval?
}

enum LyricsMatcher {
    /// Lyrics whose song length differs by more than this are a different recording.
    static let maxDurationDifference: TimeInterval = 2.5

    /// Returns a 0...1 score, or nil if the candidate is not the same song.
    static func score(_ candidate: LyricsCandidate, title: String, artists: [String], duration: TimeInterval) -> Double? {
        if let d = candidate.duration, abs(d - duration) > maxDurationDifference { return nil }

        let titleScore = max(
            TitleNormalizer.similarity(candidate.trackName, title),
            TitleNormalizer.similarity(candidate.trackName, TitleNormalizer.cleanTitle(title))
        )
        let artistOptions = artists + [artists.joined(separator: ", ")]
        let artistScore = artistOptions.map { TitleNormalizer.similarity(candidate.artistName, $0) }.max() ?? 0
        guard titleScore >= 0.6, artistScore >= 0.5 else { return nil }

        let durationScore: Double
        if let d = candidate.duration {
            durationScore = 1 - abs(d - duration) / maxDurationDifference
        } else {
            durationScore = 0.3
        }
        return 0.5 * titleScore + 0.3 * artistScore + 0.2 * durationScore
    }
}
