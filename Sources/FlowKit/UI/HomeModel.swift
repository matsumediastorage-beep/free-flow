import Foundation

/// What the Home screen says: which dictation is the latest, the captions, and
/// the weekly summary. Every date is read with the calendar, time zone and
/// locale passed in.
struct HomeModel {
    /// Characters. A longer dictation starts collapsed.
    static let expandThreshold = 420
    static let collapsedLineLimit = 8

    private static let earlierCount = 3

    /// The newest dictation, whatever order the entries came in.
    let latest: DictationEntry?
    /// The next three, newest first.
    let earlier: [DictationEntry]
    let earlierHeading: String
    /// Nil with no history.
    let cardCaption: String?
    let needsExpand: Bool
    /// Nil when nothing was dictated in the last seven days.
    let summary: String?

    private let clock: Clock

    init(
        entries: [DictationEntry],
        now: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) {
        let clock = Clock(now: now, calendar: calendar, locale: locale)
        let newestFirst = entries.sorted { $0.createdAt > $1.createdAt }
        let latest = newestFirst.first
        let earlier = Array(newestFirst.dropFirst().prefix(Self.earlierCount))

        self.clock = clock
        self.latest = latest
        self.earlier = earlier
        earlierHeading = earlier.allSatisfy { clock.isToday($0.createdAt) } ? "Earlier today" : "Earlier"
        cardCaption = latest.map {
            "Last dictation, " + clock.sinceOrAt($0.createdAt) + Self.appSuffix(for: $0)
        }
        needsExpand = (latest?.finalText.count ?? 0) > Self.expandThreshold
        summary = Self.summary(
            of: HistoryInsights(entries: entries, now: now, calendar: calendar), locale: locale)
    }

    func rowCaption(for entry: DictationEntry) -> String {
        clock.timeOrDay(entry.createdAt) + Self.appSuffix(for: entry)
    }

    private static func appSuffix(for entry: DictationEntry) -> String {
        guard let app = entry.appName, !app.isEmpty else { return "" }
        return " in \(app)"
    }

    private static func summary(of insights: HistoryInsights, locale: Locale) -> String? {
        let words = insights.wordsThisWeek
        guard words > 0 else { return nil }
        let count = words.formatted(.number.locale(locale))
        let opening = "\(count) \(words == 1 ? "word" : "words") this week"
        guard let saved = HistoryInsights.spokenDuration(insights.timeSavedThisWeek) else {
            return opening + "."
        }
        return opening + ", about \(saved) saved compared with typing."
    }
}

/// Puts a moment into words, relative to a fixed "now".
private struct Clock {
    let now: Date
    let calendar: Calendar
    let locale: Locale

    func isToday(_ date: Date) -> Bool {
        calendar.isDate(date, inSameDayAs: now)
    }

    /// "just now", "2 minutes ago", "at 10:42", "yesterday at 10:42" or
    /// "Dec 28 at 10:42". Under an hour the day doesn't matter, so 23:50 read
    /// at 00:20 is "30 minutes ago". A future date (the Mac's clock was
    /// changed) is "just now".
    func sinceOrAt(_ date: Date) -> String {
        let elapsed = now.timeIntervalSince(date)
        if elapsed < 60 { return "just now" }
        if elapsed < 3600 {
            let minutes = Int(elapsed / 60)
            return minutes == 1 ? "1 minute ago" : "\(minutes) minutes ago"
        }
        if isToday(date) { return "at \(time(date))" }
        if isYesterday(date) { return "yesterday at \(time(date))" }
        return "\(day(date)) at \(time(date))"
    }

    /// "10:42", "Yesterday" or "Dec 28".
    func timeOrDay(_ date: Date) -> String {
        if isToday(date) { return time(date) }
        if isYesterday(date) { return "Yesterday" }
        return day(date)
    }

    /// `Calendar.isDateInYesterday` reads the real clock, so it can't be used.
    private func isYesterday(_ date: Date) -> Bool {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return false }
        return calendar.isDate(date, inSameDayAs: yesterday)
    }

    private func time(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(
                date: .omitted, time: .shortened,
                locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    private func day(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .month(.abbreviated).day())
    }
}
