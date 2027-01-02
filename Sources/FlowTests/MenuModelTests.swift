import Foundation

@testable import FlowKit

/// What the menu bar item lists, and how a dictation is cut to one line there.
@MainActor func registerMenuModelTests(_ suite: TestSuite) async {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func entries(_ n: Int) -> [DictationEntry] { (0..<n).map {
        DictationEntry(createdAt: now.addingTimeInterval(-Double($0) * 600), rawText: "r", finalText: "Dictation \($0)", audioDuration: 1, appName: nil) } }
    func model(_ e: [DictationEntry], missing: [Permission] = [], readiness: Readiness = .ready, handsFree: Bool = false) -> MenuModel {
        MenuModel(missing: missing, readiness: readiness, hotkeyName: "Left Shift", handsFree: handsFree, entries: e) }
    await suite.test("the menu offers the last dictation and the three before it") {
        let e = entries(5), items = model(e.shuffled()).items
        suite.expectEqual(items, [.note("Ready · hold Left Shift to dictate"), .separator, .copyLast, .pasteLast, .recentHeading,
            .recent(id: e[1].id, title: "Dictation 1"), .recent(id: e[2].id, title: "Dictation 2"), .recent(id: e[3].id, title: "Dictation 3"),
            .separator, .open, .separator, .quit])
        let home = HomeModel(entries: e, now: now).earlier.map(\.id)
        suite.expectEqual(items.compactMap { if case .recent(let id, _) = $0 { return id } else { return nil } }, home)
    }
    await suite.test("with one dictation there is no Recent, and with none no dictation items") {
        suite.expectEqual(model(entries(1)).items, [.note("Ready · hold Left Shift to dictate"), .separator, .copyLast, .pasteLast, .separator, .open, .separator, .quit])
        suite.expectEqual(model([]).items, [.note("Ready · hold Left Shift to dictate"), .separator, .open, .separator, .quit])
    }
    await suite.test("the status lines are the ones the menu has today") {
        suite.expectEqual(Array(model([], missing: [.accessibility, .microphone]).items.prefix(4)),
            [.note("Setup needed — 2 permissions"), .grant(.accessibility), .grant(.microphone), .separator])
        let loading = model([], readiness: .loading(.loading(0.4)), handsFree: true)
        suite.expectEqual(Array(loading.items.prefix(3)), [.note("Loading speech model… 40%"), .note("Hands-free mode on"), .separator])
    }
    await suite.test("after a load that failed, the menu says so and how to try again") {
        suite.expectEqual(Array(model([], readiness: .failed).items.prefix(3)),
            [.note("The speech model didn't load"), .note("Hold Left Shift to try again"), .separator])
        // No key to hold until the permissions are granted.
        suite.expectEqual(Array(model([], missing: [.microphone], readiness: .failed).items.prefix(4)),
            [.note("Setup needed — 1 permission"), .grant(.microphone), .note("The speech model didn't load"), .separator])
    }
    await suite.test("the menu says when the model is warming up, and counts one permission in the singular") {
        let warming = model([], readiness: .loading(.warming))
        suite.expectEqual(Array(warming.items.prefix(2)), [.note("Getting the speech model ready…"), .separator])
        suite.expectEqual(model([], missing: [.microphone]).items.first, .note("Setup needed — 1 permission"))
    }
    await suite.test("the menu explains a load that is taking long, and never invites a hold that cannot record") {
        let long = model([], readiness: .loading(.takingLong))
        suite.expectEqual(Array(long.items.prefix(4)), [.note("Getting the speech model ready…"),
            .note("A new version takes a few minutes, once."), .note("Keep Dictate open."), .separator])
        // Whatever the pill is showing at the time: the menu is told of the
        // load itself, so a notice over the pill cannot bring the invitation back.
        for phase in [PreparePhase.loading(0.4), .warming, .takingLong] {
            for case .note(let text) in model([], readiness: .loading(phase)).items {
                suite.expect(!text.contains("Left Shift"), "\(phase): \(text)")
                suite.expect(text.count <= MenuModel.titleLimit, "too wide for the menu: \(text)")
            }
        }
    }
    await suite.test("a menu title is one line of at most 48 characters a person sees") {
        suite.expectEqual(MenuModel.title(for: "Short one."), "Short one.")
        suite.expectEqual(MenuModel.title(for: "  First line.\nSecond line.  "), "First line. Second line.")
        suite.expectEqual(MenuModel.title(for: "One.\r\n\r\n  Two.\n\nThree."), "One. Two. Three.")
        let long = MenuModel.title(for: String(repeating: "x", count: 500))
        suite.expectEqual(long.count, 48); suite.expect(long.hasSuffix("…"), long)
        suite.expectEqual(MenuModel.title(for: String(repeating: "x", count: 48)).count, 48)
        suite.expectEqual(MenuModel.title(for: String(repeating: "あ", count: 60)).count, 48)
        suite.expectEqual(MenuModel.title(for: String(repeating: "👩‍👩‍👧", count: 60)).count, 48)
    }
    await suite.test("a dictation's lines join into one, whatever broke them") {
        suite.expectEqual("  Shopping list:\ngrey card stock\r\n\r\n  two rolls\u{2028}of tape  ".onOneLine,
            "Shopping list: grey card stock two rolls of tape")
        suite.expectEqual("One  line.".onOneLine, "One  line.")
        suite.expectEqual("\n \n".onOneLine, "")
        let long = String(repeating: "x", count: 500)
        suite.expectEqual(long.onOneLine, long, "not cut")
    }
}
