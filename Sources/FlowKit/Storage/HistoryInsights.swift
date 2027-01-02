import Foundation

/// Word-level comparison of what was heard against what was pasted, so the
/// dashboard can show exactly what the AI pass fixed.
enum WordDiff {

    enum Piece: Equatable, Sendable {
        case same(String)
        case added(String)
        case removed(String)
    }

    /// Longest-common-subsequence over words, compared loosely (case and
    /// punctuation ignored) so "hello," → "Hello." doesn't count as a fix.
    static func pieces(from raw: String, to final: String) -> [Piece] {
        let a = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        let b = final.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !a.isEmpty || !b.isEmpty else { return [] }
        // Keep it cheap on very long dictations.
        guard a.count * b.count <= 250_000 else { return b.map { .same($0) } }

        let ka = a.map(key), kb = b.map(key)
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] =
                    ka[i] == kb[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }

        var result: [Piece] = []
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if ka[i] == kb[j] {
                result.append(.same(b[j])); i += 1; j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                result.append(.removed(a[i])); i += 1
            } else {
                result.append(.added(b[j])); j += 1
            }
        }
        while i < a.count { result.append(.removed(a[i])); i += 1 }
        while j < b.count { result.append(.added(b[j])); j += 1 }
        return result
    }

    /// How many words the AI pass changed, added or removed.
    static func changeCount(from raw: String, to final: String) -> Int {
        let pieces = pieces(from: raw, to: final)
        let added = pieces.filter { if case .added = $0 { return true } else { return false } }.count
        let removed = pieces.filter { if case .removed = $0 { return true } else { return false } }.count
        return max(added, removed)
    }

    private static func key(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }
}

/// The numbers on the Home screen.
struct HistoryInsights {
    let wordsThisWeek: Int
    /// Time saved over the same seven days as `wordsThisWeek`.
    let timeSavedThisWeek: TimeInterval

    init(entries: [DictationEntry], now: Date = Date(), calendar: Calendar = .current) {
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let week = entries.filter { $0.createdAt >= weekAgo }
        wordsThisWeek = week.reduce(0) { $0 + $1.wordCount }
        timeSavedThisWeek = week.reduce(0) { $0 + $1.timeSaved }
    }

    /// A length of time in words: "38 minutes", "1.5 hours". Always rounded
    /// down, and nil under a minute.
    static func spokenDuration(_ seconds: TimeInterval) -> String? {
        if seconds < 60 { return nil }
        if seconds < 3600 {
            let minutes = Int(seconds / 60)
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        }
        let tenths = Int(seconds) / 360
        if tenths == 10 { return "1 hour" }
        return tenths % 10 == 0 ? "\(tenths / 10) hours" : "\(tenths / 10).\(tenths % 10) hours"
    }
}
