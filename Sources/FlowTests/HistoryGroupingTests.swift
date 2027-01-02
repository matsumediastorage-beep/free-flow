import Foundation

@testable import FlowKit

/// How History sorts dictations into days, and what its search finds.
@MainActor func registerHistoryGroupingTests(_ suite: TestSuite) async {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let loc = Locale(identifier: "en_US@hours=h23")
    func at(_ d: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))! }
    func entry(_ d: Int, _ h: Int, _ final: String, raw: String? = nil, pinned: Bool = false) -> DictationEntry {
        DictationEntry(createdAt: at(d, h), rawText: raw ?? final, finalText: final, audioDuration: 2, appName: "Mail", isPinned: pinned) }
    let all = [entry(31, 12, "Send it to Blair.", raw: "send it to blare"), entry(31, 9, "Lunch at noon."),
               entry(30, 9, "Pinned note.", pinned: true), entry(30, 8, "Call Kenji."), entry(28, 8, "Book the studio.")]
    func groups(_ q: String) -> [HistoryGroup] { HistoryGrouping.groups(entries: all, query: q, now: at(31, 14), calendar: cal, locale: loc) }
    await suite.test("History groups by day with pinned first") {
        suite.expectEqual(groups("").map(\.title), ["Pinned", "Today", "Yesterday", "Monday, Dec 28"])
        suite.expectEqual(groups("")[1].entries.map(\.finalText), ["Send it to Blair.", "Lunch at noon."])
        suite.expectEqual(groups("")[2].entries.map(\.finalText), ["Call Kenji."])
    }
    await suite.test("History search matches the final or the raw text, ignoring case and outer spaces") {
        suite.expectEqual(groups("  BLAIR ").flatMap(\.entries).count, 1)
        suite.expectEqual(groups("blare").flatMap(\.entries).count, 1)
        suite.expectEqual(groups("zebra"), [])
    }
    await suite.test("a History row counts one word in the singular") {
        suite.expectEqual([0, 1, 2].map(HistoryRow.words), ["0 words", "1 word", "2 words"])
    }
    await suite.test("a History row shows a button, and lets it take clicks, by one rule") {
        func shown(isPinned: Bool = false, isHovering: Bool = false, focused: HistoryRow.RowButton? = nil) -> [HistoryRow.RowButton] {
            HistoryRow.RowButton.allCases.filter {
                HistoryRow.shows($0, isPinned: isPinned, isHovering: isHovering, focusedButton: focused) }
        }
        suite.expectEqual(HistoryRow.RowButton.allCases, [.pin, .paste, .delete, .copy])
        suite.expectEqual(shown(), [.copy], "neither hovered nor focused")
        suite.expectEqual(shown(isPinned: true), [.pin, .copy], "pinned, neither hovered nor focused")
        for isPinned in [false, true] {
            suite.expectEqual(shown(isPinned: isPinned, isHovering: true), HistoryRow.RowButton.allCases, "hovered")
            for button in HistoryRow.RowButton.allCases {
                suite.expectEqual(shown(isPinned: isPinned, focused: button), HistoryRow.RowButton.allCases, "the keyboard is on \(button)")
            }
        }
    }
}
