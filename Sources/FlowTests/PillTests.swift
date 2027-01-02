import AppKit
import SwiftUI

@testable import FlowKit

/// The floating pill: what it shows in each state, and where it sits.
@MainActor
func registerPillTests(_ suite: TestSuite) async {

    await suite.test("the pill shows the microphone while working, brightest while listening") {
        suite.expectEqual(PillView.indicator(for: .listening), .mic(bright: true))
        for state in [
            DictationState.starting, .transcribing, .polishing, .preparing(.warming),
            .preparing(.loading(0.4)), .preparing(.takingLong),
        ] {
            suite.expectEqual(PillView.indicator(for: state), .mic(bright: false))
        }
        suite.expectEqual(PillView.indicator(for: .finished("ok")), .checkmark)
        suite.expectEqual(PillView.indicator(for: .failed("no")), .warning)
        suite.expectEqual(PillView.indicator(for: .idle), .nothing)
    }

    await suite.test("the pill's colours are the purple of the microphone in the app icon") {
        // Read off the icon's own artwork, a little above the middle of the
        // microphone, where it is evenly lit.
        guard let data = FileManager.default.contents(atPath: "Resources/artwork/app-icon-source.png"),
            let icon = NSBitmapImageRep(data: data),
            let sample = icon.colorAt(x: icon.pixelsWide / 2, y: Int(Double(icon.pixelsHigh) * 0.46))?
                .usingColorSpace(.sRGB)
        else {
            suite.expect(false, "the icon's artwork could not be read")
            return
        }
        // Lit and tinted: the microphone, and not the dark button behind it.
        suite.expect(
            sample.saturationComponent > 0.05 && sample.brightnessComponent > 0.8,
            "sampled off the microphone")
        let iconHue = sample.hueComponent * 360
        for (name, hex) in [
            ("microphone", Palette.pillMic), ("bars and lines", Palette.pillAccent),
            ("glow", Palette.pillGlow),
        ] {
            let hue = Theme.nsColor(hex).hueComponent * 360
            suite.expect(
                abs(hue - iconHue) <= 6,
                "\(name) is at hue \(Int(hue)), and the icon's microphone is at \(Int(iconHue))")
        }
        // Light enough to read as lit on the dark capsule.
        suite.expect(Palette.contrast(Palette.pillAccent, Palette.pillTop) >= 6, "bars on the pill")
    }

    await suite.test("the pill stays away for a quick load and comes out for a long one") {
        func presence(_ state: DictationState, firstRun: Bool) -> PillPresence {
            OverlayController.presence(for: state, showsModelLoading: firstRun)
        }
        // An ordinary launch: the model is on disk and loads in seconds.
        suite.expectEqual(presence(.preparing(.warming), firstRun: false), .hidden)
        suite.expectEqual(presence(.preparing(.loading(0.4)), firstRun: false), .hidden)
        // Minutes, and the person has to know to wait and not to quit.
        suite.expectEqual(presence(.preparing(.takingLong), firstRun: false), .shown)
        // A first run shows its download from the start.
        for phase in [PreparePhase.loading(0.4), .warming, .takingLong] {
            suite.expectEqual(presence(.preparing(phase), firstRun: true), .shown)
        }
        for firstRun in [false, true] {
            suite.expectEqual(presence(.idle, firstRun: firstRun), .hiddenAfterPause)
            for state in [
                DictationState.starting, .listening, .transcribing, .polishing, .finished("ok"),
                .failed("no"),
            ] {
                suite.expectEqual(presence(state, firstRun: firstRun), .shown, "\(state)")
            }
        }
    }

    await suite.test("what the pill says about a wait is one thought, said the same way everywhere") {
        let reason = "This can take a few minutes."
        suite.expectEqual(SetupCopy.reason, reason)
        suite.expectEqual(SetupCopy.pill, "Getting ready. \(reason) Keep Dictate open.")
        suite.expectEqual(SetupCopy.stillGettingReady(long: true), "Still getting ready. \(reason)")
        // True whether the wait turns out to be seconds or minutes, and says
        // where to look for the end of it.
        suite.expectEqual(
            SetupCopy.stillGettingReady(long: false), "Still getting ready. It will say Ready here.")
        suite.expectEqual(SetupCopy.ready(hotkeyName: "Fn"), "Ready. Hold Fn to talk.")
    }

    // Makes a panel, though it never goes on screen.
    guard !skipRendering else { return }

    await suite.test("every message about the wait fits in the pill's two lines") {
        let font = Theme.uiNSFont(13, weight: .medium)
        let line = font.ascender - font.descender + font.leading
        func lines(_ text: String, width: CGFloat) -> CGFloat {
            let box = (text as NSString).boundingRect(
                with: NSSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
            return (box.height / line).rounded()
        }
        for text in [
            SetupCopy.pill, SetupCopy.stillGettingReady(long: true),
            SetupCopy.stillGettingReady(long: false),
        ] {
            // Ten narrower than the 300 the pill allows, for a Mac that measures wider.
            suite.expect(lines(text, width: 290) <= 2, "\(lines(text, width: 290)) lines: \(text)")
        }
        let size = pillFittingSize(.preparing(.takingLong))
        let room = PillView.shadowRoom.top + 10 + 2 * line + 10 + PillView.shadowRoom.bottom
        suite.expect(size.height >= room, "\(size.height) tall, and two lines need \(room)")
        // The microphone, the bars, and no more than 300 of words.
        let limit = pillFittingSize(.idle).width + 20 + 9 + 39 + 9 + 300
        suite.expect(size.width <= limit + 5, "\(size.width) wide, and the limit is \(limit)")
    }

    await suite.test("the pill stays 72 above the bottom, with clear room around it for its shadow") {
        let origin = OverlayPanel.origin(in: NSRect(x: 100, y: 50, width: 1440, height: 800), size: NSSize(width: 300, height: 124))
        suite.expectEqual(origin, NSPoint(x: 670, y: 64))  // 100 + 720 - 150;  50 + 72 - 58
        let panel = OverlayPanel { PillView(state: .listening, level: 0.5, handsFree: false, reduceMotion: true) }
        suite.expectEqual(panel.hasShadow, false)
        suite.expect(panel.ignoresMouseEvents, "clicks pass through the clear area")
        suite.expect((panel.contentView?.fittingSize.height ?? 0) >= 40 + 22 + 58, "room for the shadow")
    }

    await suite.test("the pill has room for both lines of a two-line message, and is no wider for it") {
        let size = pillFittingSize(.failed(DictationController.copiedOnlyMessage))
        let font = Theme.uiNSFont(13, weight: .medium)
        let twoLines = 2 * (font.ascender - font.descender + font.leading)
        let room = PillView.shadowRoom.top + 10 + twoLines + 10 + PillView.shadowRoom.bottom
        suite.expect(size.height >= room, "\(size.height) tall, and two lines need \(room)")
        // The warning symbol is under 20 wide. Its exact width, like the text's,
        // is macOS's to decide, and this has to pass on other versions too.
        let limit = pillFittingSize(.idle).width + 20 + 9 + 300
        suite.expect(size.width <= limit, "\(size.width) wide, and the limit is \(limit)")
    }

    await suite.test("one-line states are one line tall and as wide as what they show") {
        // Worked out from the text as this Mac measures it, not written down:
        // the font and the symbols differ a little between versions of macOS.
        func text(_ string: String) -> CGFloat {
            (string as NSString).size(
                withAttributes: [.font: Theme.uiNSFont(13, weight: .medium)]).width
        }
        let clear = PillView.shadowRoom.leading + 12 + 14 + PillView.shadowRoom.trailing
        // Seven bars of 3 with 3 between them.
        let gap: CGFloat = 9, mic: CGFloat = 20, bars: CGFloat = 39, symbol: CGFloat = 16
        let long = String(repeating: "word ", count: 40)
        let widths: [(DictationState, CGFloat)] = [
            (.idle, clear),
            (.listening, clear + mic + gap + bars),
            (.transcribing, clear + mic + gap + bars + gap + text("Transcribing")),
            (.preparing(.loading(0.4)),
                clear + mic + gap + 90 + gap + text("Downloading speech model · 40%")),
            (.finished("Sent the notes to Kenji."),
                clear + symbol + gap + text("Sent the notes to Kenji.")),
            (.finished(long), clear + symbol + gap + 320),  // cut at its limit
            (.failed("Transcription failed."),
                clear + symbol + gap + text("Transcription failed.")),
        ]
        for (state, width) in widths {
            let size = pillFittingSize(state)
            // 40 of capsule, and the room for its shadow above and below.
            suite.expectEqual(size.height, 120, "\(state)")
            suite.expect(
                abs(size.width - width) <= 5, "\(state) is \(size.width) wide, not about \(width)")
        }
        suite.expectEqual(
            pillFittingSize(.finished(long + long)), pillFittingSize(.finished(long)),
            "no wider for more text")
    }

    await suite.test("the finished pill reads a list as one line") {
        suite.expectEqual(
            pillFittingSize(.finished("Grey card.\n\nTape.")), pillFittingSize(.finished("Grey card. Tape.")))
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
        // A window sits on whole points, so one of odd width is half a point off.
        suite.expect(
            abs(frames[1].midX - visible.midX) <= 0.5, "centred: \(frames[1].midX)")
        suite.expectEqual(frames[2], frames[0], "back as it was")
    }
}

/// The size `OverlayPanel` gives its content in this state.
@MainActor
func pillFittingSize(_ state: DictationState) -> NSSize {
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
