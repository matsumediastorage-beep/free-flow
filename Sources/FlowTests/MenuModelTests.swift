import Foundation

@testable import FlowKit

/// What the menu bar item lists, and how a dictation is cut to one line there.
@MainActor func registerMenuModelTests(_ suite: TestSuite) async {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func entries(_ n: Int) -> [DictationEntry] { (0..<n).map {
        DictationEntry(createdAt: now.addingTimeInterval(-Double($0) * 600), rawText: "r", finalText: "Dictation \($0)", audioDuration: 1, appName: nil) } }
    func model(_ e: [DictationEntry], missing: [Permission] = [], ready: Bool = true) -> MenuModel {
        MenuModel(missing: missing, isReady: ready, hotkeyName: "Left Shift", state: .idle, handsFree: false, entries: e) }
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
        suite.expectEqual(Array(model([], ready: false).items.prefix(1)), [.note("Hold Left Shift to dictate")])
        suite.expectEqual(Array(model([], missing: [.accessibility, .microphone]).items.prefix(3)),
            [.note("Setup needed — 2 permissions"), .grant(.accessibility), .grant(.microphone)])
        let loading = MenuModel(missing: [], isReady: false, hotkeyName: "Left Shift", state: .preparing(.loading(0.4)), handsFree: true, entries: [])
        suite.expectEqual(Array(loading.items.prefix(3)), [.note("Hold Left Shift to dictate"), .note("Loading speech model… 40%"), .note("Hands-free mode on")])
    }
    await suite.test("the menu says when the model is warming up, and counts one permission in the singular") {
        let warming = MenuModel(missing: [], isReady: false, hotkeyName: "Left Shift", state: .preparing(.warming), handsFree: false, entries: [])
        suite.expectEqual(Array(warming.items.prefix(3)), [.note("Hold Left Shift to dictate"), .note("Getting the speech model ready…"), .separator])
        suite.expectEqual(model([], missing: [.microphone]).items.first, .note("Setup needed — 1 permission"))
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
