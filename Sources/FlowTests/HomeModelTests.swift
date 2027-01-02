import Foundation

@testable import FlowKit

@MainActor func registerHomeModelTests(_ suite: TestSuite) async {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let loc = Locale(identifier: "en_US@hours=h23")
    func at(_ d: Int, _ h: Int, _ m: Int, _ s: Int = 0) -> Date {      // December 2026
        cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m, second: s))! }
    func entry(_ date: Date, app: String? = "Mail", words: Int = 3, audio: TimeInterval = 0) -> DictationEntry {
        let text = Array(repeating: "word", count: words).joined(separator: " ")
        return DictationEntry(createdAt: date, rawText: text, finalText: text, audioDuration: audio, appName: app) }
    func model(_ entries: [DictationEntry], now: Date) -> HomeModel {
        HomeModel(entries: entries, now: now, calendar: cal, locale: loc) }
    let now = at(31, 14, 44)

    await suite.test("Home picks the newest dictation and the three before it") {
        let five = [at(31, 9, 0), at(31, 14, 42), at(30, 10, 0), at(31, 12, 0), at(31, 10, 0)].map { entry($0) }
        let m = model(five, now: now)
        suite.expectEqual(m.latest?.createdAt, at(31, 14, 42))
        suite.expectEqual(m.earlier.map(\.createdAt), [at(31, 12, 0), at(31, 10, 0), at(31, 9, 0)])
        suite.expectEqual(m.earlierHeading, "Earlier today")
        suite.expectEqual(model(Array(five.prefix(3)), now: now).earlierHeading, "Earlier")     // one is from yesterday
        suite.expectEqual(model(Array(five.prefix(2)), now: now).earlier.count, 1)
    }
    await suite.test("Home with no history shows nothing to copy") {
        let m = model([], now: now)
        suite.expect(m.latest == nil && m.earlier.isEmpty && m.cardCaption == nil && m.summary == nil, "empty")
        suite.expectEqual(m.needsExpand, false)
    }
    await suite.test("the card says when and where the last dictation went") {
        @MainActor func card(_ date: Date, app: String? = "Mail") -> String? { model([entry(date, app: app)], now: now).cardCaption }
        suite.expectEqual(card(at(31, 14, 43, 30), app: "Slack"), "Last dictation, just now in Slack")
        suite.expectEqual(card(at(31, 14, 43)), "Last dictation, 1 minute ago in Mail")
        suite.expectEqual(card(at(31, 14, 42)), "Last dictation, 2 minutes ago in Mail")
        suite.expectEqual(card(at(31, 13, 45), app: nil), "Last dictation, 59 minutes ago")
        suite.expectEqual(card(at(31, 10, 42)), "Last dictation, at 10:42 in Mail")
        suite.expectEqual(card(at(30, 10, 42)), "Last dictation, yesterday at 10:42 in Mail")
        suite.expectEqual(card(at(28, 10, 42)), "Last dictation, Dec 28 at 10:42 in Mail")
        suite.expectEqual(card(at(28, 10, 42), app: ""), "Last dictation, Dec 28 at 10:42")
    }
    await suite.test("clock edges: across midnight, and a date in the future") {
        let m = model([entry(at(30, 23, 50))], now: at(31, 0, 20))
        suite.expectEqual(m.cardCaption, "Last dictation, 30 minutes ago in Mail")
        suite.expectEqual(m.rowCaption(for: m.latest!), "Yesterday in Mail")
        suite.expectEqual(model([entry(at(31, 14, 49))], now: now).cardCaption, "Last dictation, just now in Mail")
    }
    await suite.test("an Earlier row says when and where") {
        let m = model([], now: now)
        suite.expectEqual(m.rowCaption(for: entry(at(31, 10, 42))), "10:42 in Mail")
        suite.expectEqual(m.rowCaption(for: entry(at(30, 10, 42))), "Yesterday in Mail")
        suite.expectEqual(m.rowCaption(for: entry(at(28, 10, 42))), "Dec 28 in Mail")
        suite.expectEqual(m.rowCaption(for: entry(at(28, 10, 42), app: nil)), "Dec 28")
    }
    await suite.test("times follow the Mac's own format") {
        let us = HomeModel(entries: [entry(at(31, 10, 42))], now: now, calendar: cal, locale: Locale(identifier: "en_US"))
        suite.expect(us.cardCaption?.hasSuffix("AM in Mail") == true, us.cardCaption ?? "nil")
    }
    await suite.test("long dictations start collapsed") {
        @MainActor func long(_ n: Int) -> HomeModel {
            let text = String(repeating: "a", count: n)
            return model([DictationEntry(createdAt: now, rawText: text, finalText: text, audioDuration: 1, appName: nil)], now: now) }
        suite.expectEqual(long(420).needsExpand, false); suite.expectEqual(long(421).needsExpand, true)
    }
    await suite.test("the summary covers the last seven days, in words") {
        @MainActor func summary(_ words: Int, audio: TimeInterval = 0, extra: [DictationEntry] = []) -> String? {
            model([entry(at(31, 10, 0), words: words, audio: audio)] + extra, now: now).summary }
        suite.expectEqual(summary(1240, audio: 60, extra: [entry(at(23, 10, 0), words: 400)]),   // eight days old: not counted
            "1,240 words this week, about 30 minutes saved compared with typing.")
        suite.expectEqual(summary(40), "40 words this week, about 1 minute saved compared with typing.")
        suite.expectEqual(summary(1), "1 word this week.")
        suite.expectEqual(summary(3600), "3,600 words this week, about 1.5 hours saved compared with typing.")
        suite.expectEqual(summary(4800), "4,800 words this week, about 2 hours saved compared with typing.")
        suite.expectEqual(model([entry(at(20, 10, 0), words: 400)], now: now).summary, nil)
        suite.expectEqual(HistoryInsights.spokenDuration(59), nil)
        suite.expectEqual(HistoryInsights.spokenDuration(3600), "1 hour")
        suite.expectEqual(HistoryInsights.spokenDuration(3959), "1 hour")        // 1.09 hours rounds down
        suite.expectEqual(HistoryInsights.spokenDuration(7199), "1.9 hours")     // one second short of two
    }
}
