import AppKit
import SwiftUI

@testable import FlowKit

/// The floating pill: what it shows in each state, and where it sits.
@MainActor
func registerPillTests(_ suite: TestSuite) async {

    await suite.test("the pill shows its light while working, brightest while listening") {
        suite.expectEqual(PillView.indicator(for: .listening), .orb(bright: true))
        for state in [DictationState.starting, .transcribing, .polishing, .preparing(.warming), .preparing(.loading(0.4))] {
            suite.expectEqual(PillView.indicator(for: state), .orb(bright: false))
        }
        suite.expectEqual(PillView.indicator(for: .finished("ok")), .checkmark)
        suite.expectEqual(PillView.indicator(for: .failed("no")), .warning)
        suite.expectEqual(PillView.indicator(for: .idle), .nothing)
    }

    // Makes a panel, though it never goes on screen.
    guard !skipRendering else { return }

    await suite.test("the pill stays 72 above the bottom, with clear room around it for its shadow") {
        let origin = OverlayPanel.origin(in: NSRect(x: 100, y: 50, width: 1440, height: 800), size: NSSize(width: 300, height: 124))
        suite.expectEqual(origin, NSPoint(x: 670, y: 64))  // 100 + 720 - 150;  50 + 72 - 58
        let panel = OverlayPanel { PillView(state: .listening, level: 0.5, handsFree: false, reduceMotion: true) }
        suite.expectEqual(panel.hasShadow, false)
        suite.expect(panel.ignoresMouseEvents, "clicks pass through the clear area")
        suite.expect((panel.contentView?.fittingSize.height ?? 0) >= 40 + 22 + 58, "room for the shadow")
    }
}
