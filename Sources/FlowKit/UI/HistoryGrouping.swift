import Foundation

/// One heading in History and the dictations under it.
struct HistoryGroup: Identifiable, Equatable {
    let title: String
    let entries: [DictationEntry]

    var id: String { title }
}

/// Which dictations History shows, and under which headings. Every date is
/// read with the calendar, time zone and locale passed in.
enum HistoryGrouping {

    /// Pinned dictations first, then the rest by day, newest day first. Within
    /// a group they stay in the order they came in. A query keeps the ones
    /// whose final or raw text contains it.
    static func groups(
        entries: [DictationEntry],
        query: String,
        now: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [HistoryGroup] {
        let matches = filter(entries, by: query, locale: locale)

        var result: [HistoryGroup] = []
        let pinned = matches.filter(\.isPinned)
        if !pinned.isEmpty {
            result.append(HistoryGroup(title: "Pinned", entries: pinned))
        }

        let byDay = Dictionary(grouping: matches.filter { !$0.isPinned }) {
            calendar.startOfDay(for: $0.createdAt)
        }
        for day in byDay.keys.sorted(by: >) {
            result.append(
                HistoryGroup(
                    title: title(for: day, now: now, calendar: calendar, locale: locale),
                    entries: byDay[day] ?? []))
        }
        return result
    }

    private static func filter(
        _ entries: [DictationEntry], by query: String, locale: Locale
    ) -> [DictationEntry] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return entries }
        return entries.filter { entry in
            [entry.finalText, entry.rawText].contains {
                $0.range(of: query, options: .caseInsensitive, locale: locale) != nil
            }
        }
    }

    /// "Today", "Yesterday" or "Monday, Dec 28". `Calendar.isDateInToday` and
    /// its neighbour read the real clock, so they can't be used.
    private static func title(
        for day: Date, now: Date, calendar: Calendar, locale: Locale
    ) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(day, inSameDayAs: yesterday)
        {
            return "Yesterday"
        }
        return day.formatted(
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.wide).month().day())
    }
}
