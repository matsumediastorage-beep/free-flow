import Foundation

@testable import FlowKit

@MainActor func registerWordsTests(_ suite: TestSuite) async {
    await suite.test("adding words splits a comma list and skips what is already there") {
        suite.expectEqual(WordList.adding(" Blair ,,Supabase,Blair", to: ["Kenji"]), ["Kenji", "Blair", "Supabase"])
        suite.expectEqual(WordList.adding("Kenji", to: ["Kenji"]), ["Kenji"])
        suite.expectEqual(WordList.adding("   ", to: []), [])
        suite.expectEqual(WordList.adding("kenji", to: ["Kenji"]), ["Kenji", "kenji"])   // exact match only, as today
    }
    await suite.test("Words says when the list is not being applied") {
        suite.expectEqual(WordsNotice.text(for: .claude), nil); suite.expectEqual(WordsNotice.text(for: .apple), nil)
        suite.expectEqual(WordsNotice.text(for: .off), "AI cleanup is off, so these words are not being applied to what you dictate.")
        suite.expectEqual(WordsNotice.text(for: .basic), "AI cleanup can't run on this Mac right now, so these words are not being applied to what you dictate.")
    }
}
