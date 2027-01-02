import AppKit

@testable import FlowKit

/// The look: the app's name, its font, and whether its text can be read.
@MainActor
func registerThemeTests(_ suite: TestSuite) async {

    await suite.test("the interface font is Avenir Next, Regular and Medium") {
        suite.expectEqual(Theme.uiNSFont(13).fontName, "AvenirNext-Regular")
        suite.expectEqual(Theme.uiNSFont(13, weight: .medium).fontName, "AvenirNext-Medium")
        suite.expectEqual(Theme.uiNSFont(11.5).pointSize, 11.5)
        suite.expect(Theme.uiFontLoaded, "Avenir Next should be found on this Mac")
    }

    await suite.test("a missing font family falls back to the system font at the same size") {
        let font = Theme.uiNSFont(11.5, weight: .medium, family: "No Such Family 7Q")
        suite.expectEqual(font.pointSize, 11.5)
        suite.expectEqual(
            font.fontName, NSFont.systemFont(ofSize: 11.5, weight: .medium).fontName)
    }

    await suite.test("every text colour is at least 6 to 1 on each background it sits on") {
        let text = [
            Palette.textPrimary, Palette.textSecondary, Palette.textTertiary, Palette.accent,
        ]
        let grounds = [
            Palette.windowBase, Palette.sidebarBase, Palette.cardTop, Palette.cardBottom,
        ]
        for t in text {
            for g in grounds {
                suite.expect(
                    Palette.contrast(t, g) >= 6.0, String(format: "%06X on %06X", t, g))
            }
        }
        func r(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        suite.expectEqual(r(Palette.contrast(Palette.textTertiary, Palette.cardTop)), 6.06)
        suite.expectEqual(r(Palette.contrast(Palette.textPrimary, Palette.windowBase)), 17.27)
        suite.expect(
            Palette.contrast(Palette.textPrimary, Palette.rowSelected) >= 6.0, "selected row")
    }

    await suite.test("the app calls itself Dictate") {
        suite.expectEqual(AppInfo.name, "Dictate")
    }
}
