import AppKit
import Foundation

@testable import FlowKit

/// Everything `EntryActions` touches is a stand-in here: a private pasteboard,
/// and a log of what it did in which order.
@MainActor
func registerEntryActionsTests(_ suite: TestSuite) async {
    func make(
        accessibility: Bool, frontmost: Bool = false, outcome: TextInserter.Outcome = .pasted
    ) -> (EntryActions, NSPasteboard, () -> [String]) {
        let board = NSPasteboard(name: NSPasteboard.Name("FlowTests.\(UUID())"))
        var log: [String] = []
        let actions = EntryActions(
            pasteboard: board,
            isAccessibilityGranted: { accessibility },
            insert: { log.append("insert:\($0)"); return outcome },
            isFrontmost: { frontmost },
            hideWindow: { log.append("hide") },
            settle: { log.append("settle") })
        return (actions, board, { log })
    }

    await suite.test("copy puts the text on the pasteboard") {
        let (a, board, log) = make(accessibility: true)
        defer { board.releaseGlobally() }
        a.copy("hello")
        suite.expectEqual(board.string(forType: .string), "hello")
        suite.expectEqual(log(), [])
    }

    await suite.test("paste again without Accessibility copies and says so") {
        let (a, board, log) = make(accessibility: false)
        defer { board.releaseGlobally() }
        suite.expectEqual(await a.pasteIntoLastApp("hello"), .copiedOnly)
        suite.expectEqual(board.string(forType: .string), "hello")
        suite.expectEqual(log(), [])
    }

    await suite.test("paste again with Accessibility hides the window, waits, then types") {
        let (a, board, log) = make(accessibility: true)
        defer { board.releaseGlobally() }
        suite.expectEqual(await a.pasteIntoLastApp("hello"), .pasted)
        suite.expectEqual(log(), ["hide", "settle", "insert:hello"])
    }

    await suite.test("paste again reports when the inserter could only copy") {
        let (a, board, _) = make(accessibility: true, outcome: .copiedOnly)
        defer { board.releaseGlobally() }
        suite.expectEqual(await a.pasteIntoLastApp("hello"), .copiedOnly)
    }

    await suite.test("menu paste while Dictate is in front only copies") {
        let (a, board, log) = make(accessibility: true, frontmost: true)
        defer { board.releaseGlobally() }
        suite.expectEqual(await a.pasteFromMenu("hello"), .copied)
        suite.expectEqual(board.string(forType: .string), "hello")
        suite.expectEqual(log(), [])
    }

    await suite.test("menu paste without Accessibility copies and says so") {
        let (a, board, log) = make(accessibility: false)
        defer { board.releaseGlobally() }
        suite.expectEqual(await a.pasteFromMenu("hello"), .copiedOnly)
        suite.expectEqual(board.string(forType: .string), "hello")
        suite.expectEqual(log(), [])
    }

    await suite.test("menu paste with Accessibility waits for the menu to close, then types") {
        let (a, board, log) = make(accessibility: true)
        defer { board.releaseGlobally() }
        suite.expectEqual(await a.pasteFromMenu("hello"), .pasted)
        suite.expectEqual(log(), ["settle", "insert:hello"])
    }
}
