import AppKit
import Foundation

@testable import FlowKit

@MainActor
func registerTextInserterTests(_ suite: TestSuite) async {

    /// A clipboard of its own per test. Nothing here reads or writes the real
    /// one, and the keystroke is a closure, so no ⌘V is ever sent.
    func makeClipboard(holding text: String) -> NSPasteboard {
        let board = NSPasteboard(name: NSPasteboard.Name("FlowTests-\(UUID().uuidString)"))
        board.clearContents()
        board.setString(text, forType: .string)
        return board
    }

    func settles(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<400 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    await suite.test("the dictation is what's on the clipboard when the paste is sent") {
        let board = makeClipboard(holding: "what I copied earlier")
        defer { board.releaseGlobally() }
        var clipboardAtPaste: [String?] = []
        let inserter = TextInserter(
            pasteboard: board, restoreDelay: 0.05, canSendKeystrokes: { true },
            sendPaste: { clipboardAtPaste.append(board.string(forType: .string)) })

        let outcome = inserter.insert("the dictated sentence")

        suite.expectEqual(outcome, .pasted)
        suite.expectEqual(clipboardAtPaste, ["the dictated sentence"])
    }

    await suite.test("the clipboard from before the dictation comes back afterwards") {
        let board = makeClipboard(holding: "what I copied earlier")
        defer { board.releaseGlobally() }
        let inserter = TextInserter(
            pasteboard: board, restoreDelay: 0.05, canSendKeystrokes: { true }, sendPaste: {})

        inserter.insert("the dictated sentence")

        suite.expectEqual(board.string(forType: .string), "the dictated sentence")
        suite.expect(
            await settles { board.string(forType: .string) == "what I copied earlier" },
            "still holding \(board.string(forType: .string) ?? "nothing")")
    }

    await suite.test("something copied while the paste settles is not overwritten") {
        let board = makeClipboard(holding: "what I copied earlier")
        defer { board.releaseGlobally() }
        let inserter = TextInserter(
            pasteboard: board, restoreDelay: 0.1, canSendKeystrokes: { true }, sendPaste: {})

        inserter.insert("the dictated sentence")
        board.clearContents()
        board.setString("copied right after dictating", forType: .string)
        try? await Task.sleep(for: .milliseconds(300))

        suite.expectEqual(board.string(forType: .string), "copied right after dictating")
    }

    await suite.test("two dictations in a row give back the clipboard from before the first") {
        let board = makeClipboard(holding: "what I copied earlier")
        defer { board.releaseGlobally() }
        let inserter = TextInserter(
            pasteboard: board, restoreDelay: 0.1, canSendKeystrokes: { true }, sendPaste: {})

        inserter.insert("first sentence")
        try? await Task.sleep(for: .milliseconds(40))
        inserter.insert("second sentence")
        // Past both restore timers.
        try? await Task.sleep(for: .milliseconds(400))

        suite.expectEqual(board.string(forType: .string), "what I copied earlier")
    }

    await suite.test("a third dictation, after the first one's timer has passed, still gives back the original clipboard") {
        let board = makeClipboard(holding: "what I copied earlier")
        defer { board.releaseGlobally() }
        let inserter = TextInserter(
            pasteboard: board, restoreDelay: 0.3, canSendKeystrokes: { true }, sendPaste: {})

        inserter.insert("first sentence")
        try? await Task.sleep(for: .milliseconds(180))
        inserter.insert("second sentence")
        // The first timer (0.30s) has passed; the second (0.48s) has not.
        try? await Task.sleep(for: .milliseconds(200))
        inserter.insert("third sentence")
        try? await Task.sleep(for: .milliseconds(700))

        suite.expectEqual(board.string(forType: .string), "what I copied earlier")
    }

    await suite.test("without permission to send keystrokes, the dictation stays on the clipboard") {
        let board = makeClipboard(holding: "what I copied earlier")
        defer { board.releaseGlobally() }
        var pastesSent = 0
        let inserter = TextInserter(
            pasteboard: board, restoreDelay: 0.05, canSendKeystrokes: { false },
            sendPaste: { pastesSent += 1 })

        let outcome = inserter.insert("the dictated sentence")
        try? await Task.sleep(for: .milliseconds(250))

        suite.expectEqual(outcome, .copiedOnly)
        suite.expectEqual(pastesSent, 0, "sent a keystroke macOS would have dropped")
        suite.expectEqual(
            board.string(forType: .string), "the dictated sentence",
            "the only copy of the dictation was taken back off the clipboard")
    }
}
