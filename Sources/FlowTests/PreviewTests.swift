import AppKit
import SwiftUI

@testable import FlowKit
@testable import FlowPreviews

/// For a Mac with no screen session: skips every test that has to make a window.
let skipRendering = CommandLine.arguments.contains("--skip-rendering")

/// The picture tool itself, then the pictures each screen adds.
@MainActor
func registerPreviewTests(_ suite: TestSuite) async {

    await suite.test("the renderer draws at twice the size in points") {
        let size = CGSize(width: 40, height: 20)
        let rep = ViewRenderer.bitmap(Theme.windowBase.frame(width: 40, height: 20), size: size)
        suite.expectEqual(rep.pixelsWide, 80)
        suite.expectEqual(rep.pixelsHigh, 40)
        suite.expect(
            ViewRenderer.isClose(ViewRenderer.hex(rep, x: 20, y: 10), Palette.windowBase),
            "fill colour")
    }

    await suite.test("a view that does not force dark draws differently in a Light process") {
        let size = CGSize(width: 200, height: 40)
        let field = TextField("", text: .constant("word"))
            .textFieldStyle(.roundedBorder)
            .frame(width: 200, height: 40)
        let light = ViewRenderer.bitmap(field, size: size, process: .light)
        suite.expect(
            ViewRenderer.differingFraction(
                light, ViewRenderer.bitmap(field, size: size, process: .dark)) > 0.05,
            "the comparison must be able to fail")
        suite.expectEqual(
            ViewRenderer.differingFraction(
                light, ViewRenderer.bitmap(field, size: size, process: .light)), 0)
    }

    await suite.test("sample dictations are made up and fixed") {
        let entries = SampleData.entries()
        suite.expectEqual(entries.count, 9)
        suite.expectEqual(entries.first?.appName, "Slack")
        suite.expect(SampleData.longText.count > 1000, "long sample")

        suite.expectEqual(entries, SampleData.entries(), "the same every time")
        suite.expectEqual(
            entries.map(\.createdAt), entries.map(\.createdAt).sorted(by: >), "newest first")
        suite.expectEqual(entries.filter(\.isPinned).count, 1, "pinned")
        if let newest = entries.first {
            suite.expectEqual(SampleData.now.timeIntervalSince(newest.createdAt), 120)
            suite.expectEqual(
                WordDiff.changeCount(from: newest.rawText, to: newest.finalText), 2, "fixes")
            suite.expect(newest.finalText.count < 420, "the newest fits on a card")
        }
        let insights = HistoryInsights(
            entries: entries, now: SampleData.now, calendar: SampleData.calendar)
        suite.expect(
            insights.wordsThisWeek > 1000, "only \(insights.wordsThisWeek) words this week")
        for engine in CleanupEngine.allCases {
            suite.expectEqual(SampleData.settings(engine).cleanupEngine, engine)
        }
    }
}

/// Fails unless each name is in the catalog, draws at twice its stated size,
/// and draws the same pixels in a Light process as in a Dark one.
@MainActor
func expectSnapshots(_ suite: TestSuite, _ names: [String]) {
    let catalog = SnapshotCatalog.all(icon: NSImage(contentsOfFile: "Resources/AppIcon.icns"))
    for name in names {
        guard let snapshot = catalog.first(where: { $0.name == name }) else {
            suite.expect(false, "no snapshot named \(name)")
            continue
        }
        let dark = ViewRenderer.bitmap(snapshot.view, size: snapshot.size, process: .dark)
        let light = ViewRenderer.bitmap(snapshot.view, size: snapshot.size, process: .light)
        suite.expectEqual(dark.pixelsWide, Int(snapshot.size.width) * 2, "\(name) width")
        suite.expectEqual(dark.pixelsHigh, Int(snapshot.size.height) * 2, "\(name) height")
        let differing = ViewRenderer.differingFraction(dark, light)
        suite.expect(
            differing < 0.002, "\(name) changes in a Light process: \(differing) of its pixels")
    }
}
