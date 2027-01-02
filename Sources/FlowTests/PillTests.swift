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

    await suite.test("the pill has room for both lines of a two-line message, and is no wider for it") {
        let size = fittingSize(.failed(DictationController.copiedOnlyMessage))
        let font = Theme.uiNSFont(13, weight: .medium)
        let twoLines = 2 * (font.ascender - font.descender + font.leading)
        let room = PillView.shadowRoom.top + 10 + twoLines + 10 + PillView.shadowRoom.bottom
        suite.expect(size.height >= room, "\(size.height) tall, and two lines need \(room)")
        suite.expectEqual(size.width, 436)
    }

    await suite.test("one-line states keep their size") {
        let sizes: [(DictationState, CGFloat)] = [
            (.idle, 110), (.listening, 219), (.transcribing, 303), (.preparing(.loading(0.4)), 450),
            (.finished("Sent the notes to Kenji."), 274),
            (.finished(String(repeating: "word ", count: 40)), 456),
            (.failed("Transcription failed."), 254),
        ]
        for (state, width) in sizes {
            suite.expectEqual(fittingSize(state), NSSize(width: width, height: 124), "\(state)")
        }
    }

    await suite.test("the panel refits when a two-line message comes and goes, and grows upward") {
        let pill = LivePill()
        let panel = OverlayPanel { LivePillView(pill: pill) }
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 800)
        var frames: [NSRect] = []
        pill.onChange = {
            // What `OverlayController` does on every change of state, short of
            // showing the panel.
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.resize(to: panel.contentView?.fittingSize ?? .zero, animated: false)
            panel.setFrameOrigin(OverlayPanel.origin(in: visible, size: panel.frame.size))
            frames.append(panel.frame)
        }
        pill.state = .listening
        pill.state = .failed(DictationController.copiedOnlyMessage)
        pill.state = .listening
        guard frames.count == 3 else {
            suite.expect(false, "\(frames.count) changes seen")
            return
        }
        suite.expect(frames[1].height > frames[0].height, "taller for the message")
        suite.expectEqual(frames[1].minY, frames[0].minY, "the bottom stays put")
        suite.expectEqual(frames[1].midX, visible.midX)
        suite.expectEqual(frames[2], frames[0], "back as it was")
    }
}

/// The size `OverlayPanel` gives its content in this state.
@MainActor
private func fittingSize(_ state: DictationState) -> NSSize {
    let panel = OverlayPanel {
        PillView(
            state: state, level: 0.5, handsFree: false, reduceTransparency: true, reduceMotion: true)
    }
    return panel.contentView?.fittingSize ?? .zero
}

/// Tells of a change as `DictationController` does: as it is made, before
/// SwiftUI has drawn it.
@MainActor @Observable
private final class LivePill {
    var state: DictationState = .idle { didSet { onChange() } }
    @ObservationIgnored var onChange: () -> Void = {}
}

private struct LivePillView: View {
    let pill: LivePill
    var body: some View {
        PillView(
            state: pill.state, level: 0, handsFree: false, reduceTransparency: true,
            reduceMotion: true)
    }
}
