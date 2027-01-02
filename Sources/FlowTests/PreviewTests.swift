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

    await suite.test("a view that would like to be taller still draws from the top") {
        // Text that wraps is very tall at its narrowest, and a window that
        // follows its content grows to that height.
        let view = VStack(alignment: .leading, spacing: 0) {
            Theme.accent.frame(height: 20)
            Text("A note long enough to need more than one line at this width.")
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.windowBase)
        let rep = ViewRenderer.bitmap(view, size: CGSize(width: 200, height: 100))
        suite.expect(
            ViewRenderer.isClose(ViewRenderer.hex(rep, x: 100, y: 10), Palette.accent),
            "the band at the top")
        suite.expect(
            ViewRenderer.isClose(ViewRenderer.hex(rep, x: 100, y: 95), Palette.windowBase),
            "the background at the bottom")
    }

    await suite.test("a view smaller than the picture is drawn in its centre") {
        let rep = ViewRenderer.bitmap(
            Theme.accent.frame(width: 40, height: 20), size: CGSize(width: 100, height: 60))
        suite.expect(
            ViewRenderer.isClose(ViewRenderer.hex(rep, x: 50, y: 30), Palette.accent), "centre")
        for (x, y) in [(5, 5), (95, 5), (5, 55), (95, 55)] {
            suite.expect(
                !ViewRenderer.isClose(ViewRenderer.hex(rep, x: x, y: y), Palette.accent),
                "nothing at \(x), \(y)")
        }
    }

    await suite.test("a shadow falls on the side it is asked to") {
        let box = Color(white: 0.9).frame(width: 60, height: 30)
            .shadow(color: .black, radius: 4, y: 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white)
        // The box covers y 35 to 65.
        let rep = ViewRenderer.bitmap(box, size: CGSize(width: 120, height: 100))
        let above = ViewRenderer.hex(rep, x: 60, y: 30) & 0xFF
        let below = ViewRenderer.hex(rep, x: 60, y: 70) & 0xFF
        suite.expect(below + 60 < above, "\(below) below the box, \(above) above it")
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

    await suite.test("sample settings do not depend on what the process already holds") {
        // Registered defaults are shared by every `UserDefaults` in a process.
        UserDefaults.standard.register(defaults: [
            "hotkey": Hotkey.fn.rawValue, "holdThreshold": 0.55,
            "cleanupStyle": CleanupStyle.light.rawValue, "useScreenContext": false,
            "retentionDays": 365, "playSounds": false, "showInDock": false,
        ])
        let settings = SampleData.settings(.onDevice)
        suite.expectEqual(settings.hotkey, .leftShift)
        suite.expectEqual(settings.holdThreshold, 0.3)
        suite.expectEqual(settings.cleanupEngine, .onDevice)
        suite.expectEqual(settings.cleanupStyle, .polished)
        suite.expectEqual(settings.useScreenContext, true)
        suite.expectEqual(settings.retentionDays, 0)
        suite.expectEqual(settings.playSounds, true)
        suite.expectEqual(settings.showInDock, true)
    }

    await suite.test("a picture that is one flat colour is a problem") {
        let size = CGSize(width: 40, height: 20)
        let blank = Snapshot(name: "blank", size: size, view: AnyView(Theme.windowBase))
        suite.expectEqual(problems(drawing: blank), ["blank is one flat colour"])

        let speck = Theme.windowBase.overlay { Theme.accent.frame(width: 1, height: 1) }
        let drawn = Snapshot(name: "drawn", size: size, view: AnyView(speck))
        suite.expectEqual(problems(drawing: drawn), [])
    }

    await suite.test("the logo draws the picture it is given") {
        let green = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1).setFill(); rect.fill(); return true }
        let rep = ViewRenderer.bitmap(AppLogo(size: 28, image: green).background(Theme.windowBase), size: CGSize(width: 28, height: 28))
        let p = ViewRenderer.hex(rep, x: 14, y: 14)
        let (r, g, b) = (Int((p >> 16) & 0xFF), Int((p >> 8) & 0xFF), Int(p & 0xFF))
        // Not an exact colour: a picture is colour-matched as it is drawn (pure green came back as 4DFA01 when tried).
        suite.expect(g > 200 && g > r + 100 && g > b + 100, "centre should be the green test picture")
    }

    await suite.test("the main button is light, and the secondary button is dark with an edge") {
        @MainActor func pixel(_ style: some ButtonStyle, x: Int) -> UInt32 {
            let view = Button("Copy") {}.buttonStyle(style).fixedSize()
                .frame(width: 120, height: 30, alignment: .leading).background(Theme.windowBase)
            return ViewRenderer.hex(ViewRenderer.bitmap(view, size: CGSize(width: 120, height: 30)), x: x, y: 15)
        }
        suite.expect(ViewRenderer.isClose(pixel(PrimaryButtonStyle(), x: 6), Palette.textPrimary), "primary fill")
        suite.expect(ViewRenderer.isClose(pixel(SecondaryButtonStyle(), x: 0), Palette.controlBorder), "secondary edge")
        // The fill is only 2 per channel away from the window behind it, so this one is held to 1.
        suite.expect(ViewRenderer.isClose(pixel(SecondaryButtonStyle(), x: 6), Palette.controlFill, tolerance: 1), "secondary fill")
    }

    await suite.test("an empty text box draws its hint in the quiet grey") {
        let brightest = brightestPixel(inBoxHolding: "")
        suite.expect(
            !ViewRenderer.isClose(brightest, Palette.controlBorder, tolerance: 40), "no hint drawn")
        suite.expect(
            isNoBrighter(brightest, than: Palette.textTertiary, allowance: 8),
            "the hint draws as bright as #\(String(brightest, radix: 16))")
    }

    await suite.test("a text box draws what is typed in the main text colour") {
        let brightest = brightestPixel(inBoxHolding: "Illustration")
        suite.expect(
            ViewRenderer.isClose(brightest, Palette.textPrimary, tolerance: 8),
            "the text draws as bright as #\(String(brightest, radix: 16))")
    }

    await suite.test("an empty secure text box draws its hint in the quiet grey") {
        let brightest = brightestPixel(inBoxHolding: "", isSecure: true)
        suite.expect(
            !ViewRenderer.isClose(brightest, Palette.controlBorder, tolerance: 40), "no hint drawn")
        suite.expect(
            isNoBrighter(brightest, than: Palette.textTertiary, allowance: 8),
            "the hint draws as bright as #\(String(brightest, radix: 16))")
    }

    await suite.test("a secure text box does not draw what is typed") {
        let size = CGSize(width: 240, height: 30)
        @MainActor func picture(_ text: String, isSecure: Bool) -> NSBitmapImageRep {
            ViewRenderer.bitmap(
                InputField("Illustration", text: .constant(text), isSecure: isSecure)
                    .environment(\.colorScheme, .dark),
                size: size)
        }
        // Two words of one length: the dots are the same, the letters are not.
        suite.expectEqual(
            ViewRenderer.differingFraction(
                picture("mmmm", isSecure: true), picture("iiii", isSecure: true)), 0)
        suite.expect(
            ViewRenderer.differingFraction(
                picture("mmmm", isSecure: false), picture("iiii", isSecure: false)) > 0,
            "the comparison must be able to fail")
    }

    await suite.test("a text box's hint makes way for text still being composed") {
        // As a Japanese keyboard does it: on screen, but not in the binding yet.
        let size = CGSize(width: 240, height: 30)
        @MainActor func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
            backing: .buffered, defer: false)
        let host = NSHostingView(rootView: InputField("Illustration", text: .constant("")))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        settle()
        window.makeFirstResponder(textField(in: host))
        guard let editor = window.firstResponder as? NSTextView else {
            suite.expect(false, "the field did not take the focus")
            return
        }
        @MainActor func brightestPastFirstLetter() -> UInt32 {
            settle()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            return brightestPixel(rep, from: rep.pixelsWide / 6)
        }
        suite.expect(
            !isNoBrighter(brightestPastFirstLetter(), than: Palette.controlBorder, allowance: 20),
            "the hint shows while the focused box is empty")
        editor.setMarkedText(
            "か", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        suite.expect(
            isNoBrighter(brightestPastFirstLetter(), than: Palette.controlBorder, allowance: 20),
            "the hint is still there behind the composed text")
    }

    await suite.test("a text box tells VoiceOver its hint, or the label it is given instead") {
        // The field's own spoken label can't be read off screen, so this reads
        // what it is given.
        suite.expectEqual(InputField("sk-ant-…", text: .constant("")).spokenLabel, "sk-ant-…")
        suite.expectEqual(
            InputField("sk-ant-…", text: .constant(""), accessibilityLabel: "API key").spokenLabel, "API key")
    }

    await suite.test("a search box offers to clear what is typed, and the text stays clear of the button") {
        @MainActor func box(_ text: String, clears: Bool = true) -> some View {
            InputField("Search", text: .constant(text), clearLabel: clears ? "Clear search" : nil)
                .environment(\.colorScheme, .dark).background(Theme.windowBase)
        }
        /// The box's right-hand end, just inside its edge.
        @MainActor func end(_ text: String, clears: Bool = true) -> NSBitmapImageRep {
            ViewRenderer.bitmap(
                box(text, clears: clears).frame(width: 240).offset(x: -208)
                    .frame(width: 30, alignment: .leading).clipped(),
                size: CGSize(width: 30, height: 30))
        }
        let empty = end(""), typed = end("Kenji")
        suite.expect(ViewRenderer.differingFraction(empty, typed) > 0.01, "no button while there is text")
        suite.expectEqual(ViewRenderer.differingFraction(empty, end("Kenji", clears: false)), 0, "only when asked for")
        suite.expectEqual(
            ViewRenderer.differingFraction(typed, end(String(repeating: "mmmm ", count: 40))), 0,
            "long text runs under the button")
        for text in ["", "Kenji"] {
            suite.expectEqual(NSHostingView(rootView: box(text)).fittingSize.height, 30)
        }
    }

    await suite.test("struck-out words draw in the palette's quiet grey") {
        // Large enough that the middle of a letter is the colour itself.
        let words = DiffText(raw: "HHH", final: "")
            .font(Theme.ui(60, weight: .medium))
            .environment(\.colorScheme, .dark)
            .frame(width: 240, height: 100)
            .background(Theme.windowBase)
        let brightest = brightestPixel(
            ViewRenderer.bitmap(words, size: CGSize(width: 240, height: 100)))
        suite.expect(
            ViewRenderer.isClose(brightest, Palette.textTertiary),
            "struck-out words draw as #\(String(brightest, radix: 16))")
    }

    await suite.test("stacked callouts' titles line up, whatever their symbols") {
        let symbols = [
            "info.circle", "exclamationmark.triangle", "checkmark.seal", "checkmark.circle", "key",
        ]
        let edges = symbols.map { symbol in
            // The symbol is drawn dimmer than the title, so only the title counts.
            firstColumn(
                brighterThan: 0xD0,
                in: ViewRenderer.bitmap(
                    Callout(symbol: symbol, tone: .info, title: "Illustration", detail: "")
                        .background(Theme.windowBase),
                    size: CGSize(width: 240, height: 60)))
        }
        suite.expect(edges.allSatisfy { $0 != nil }, "a title was not drawn")
        suite.expectEqual(Set(edges).count, 1, "left edges, in pixels: \(edges)")
    }

    await suite.test("the catalog holds every picture the design lists") {
        suite.expectEqual(SnapshotCatalog.all(icon: nil).map(\.name).sorted(), [
            "components", "history", "history-no-results", "home", "home-empty", "home-getting-ready", "home-load-failed", "home-long", "home-min",
            "home-rename-note", "pill-failed", "pill-finished", "pill-hands-free", "pill-listening", "pill-loading", "pill-polishing",
            "pill-ready", "pill-reduce-transparency", "pill-starting", "pill-still-getting-ready", "pill-taking-long",
            "pill-transcribing", "pill-warming",
            "settings-claude-no-key", "settings-cleanup-off", "settings-min", "settings-on-device",
            "settings-on-device-unavailable", "setup", "sidebar-finish-setup", "words", "words-cleanup-off"])
    }

    await suite.test("the shared pieces draw, and stay dark") { expectSnapshots(suite, ["components"]) }

    await suite.test("the window frame draws, and stays dark in a Light process") {
        expectSnapshots(suite, ["sidebar-finish-setup"])
        let frame = WindowLayout(sidebar: SampleData.sidebar(), selection: .constant(.home), onFinishSetup: {}) { Color.clear }
        let rep = ViewRenderer.bitmap(frame, size: CGSize(width: 1120, height: 700), process: .light)
        suite.expect(ViewRenderer.isClose(ViewRenderer.hex(rep, x: 104, y: 400), Palette.sidebarBase), "sidebar background")
        suite.expect(ViewRenderer.isClose(ViewRenderer.hex(rep, x: 700, y: 650), Palette.windowBase), "detail background")
        suite.expect(ViewRenderer.isClose(ViewRenderer.hex(rep, x: 208, y: 400), Palette.hairline)
            || ViewRenderer.isClose(ViewRenderer.hex(rep, x: 207, y: 400), Palette.hairline), "sidebar edge at 208")
    }

    await suite.test("sidebar titles start 31 in from the row's edge, after symbols on one column") {
        let frame = WindowLayout(
            sidebar: SampleData.sidebar(missing: [.microphone]), selection: .constant(.home), onFinishSetup: {}
        ) { Color.clear }
        let rep = ViewRenderer.bitmap(frame, size: CGSize(width: 1120, height: 700))
        // The rows are 10 in from the window's edge, and the selected one is filled.
        // (The line above the footer is nearly the same colour.)
        let filled = (0..<350).filter { ViewRenderer.isClose(ViewRenderer.hex(rep, x: 190, y: $0), Palette.rowSelected) }
        guard let first = filled.first, let last = filled.last else {
            suite.expect(false, "no selected row")
            return
        }
        // The top point is the highlight, drawn over the fill.
        suite.expectEqual(last - first + 2, 28, "the row's height")
        // Finish setup is the row above the selected one, and three follow it.
        for index in -1...3 {
            let top = first - 1 + index * 29
            /// The drawn columns in this row, in points from the row's edge.
            @MainActor func ink(_ columns: Range<Int>) -> [CGFloat] {
                columns.filter { x in
                    (top * 2 + 6..<(top + 28) * 2 - 6).contains { y in
                        var pixel = [Int](repeating: 0, count: rep.samplesPerPixel)
                        rep.getPixel(&pixel, atX: 20 + x, y: y)
                        return pixel[0] > 0x50
                    }
                }.map { CGFloat($0) / 2 }
            }
            let symbol = ink(4..<56), title = ink(56..<120)
            guard let left = symbol.first, let right = symbol.last, let start = title.first else {
                suite.expect(false, "row \(index) is empty")
                continue
            }
            // A letter starts a point or so after its own edge, and a symbol's
            // size differs a little between versions of macOS.
            suite.expect(start >= 30.5 && start <= 33.5, "row \(index)'s title starts at \(start)")
            suite.expect(left >= 7 && right + 0.5 <= 24, "row \(index)'s symbol covers \(left) to \(right + 0.5)")
            suite.expect(
                abs((left + right + 0.5) / 2 - 15.5) <= 1, "row \(index)'s symbol is centred on \((left + right + 0.5) / 2)")
        }
    }

    await suite.test("a screen smaller than its area starts at the window's top, beside the sidebar") {
        let frame = WindowLayout(sidebar: SampleData.sidebar(), selection: .constant(.home), onFinishSetup: {}) {
            Theme.accent.frame(width: 40, height: 20)
        }
        let rep = ViewRenderer.bitmap(frame, size: CGSize(width: 1120, height: 700))
        suite.expect(ViewRenderer.isClose(ViewRenderer.hex(rep, x: 212, y: 4), Palette.accent), "top-left of the detail area")
    }

    await suite.test("Home draws, and stays dark in a Light process") {
        expectSnapshots(suite, ["home", "home-empty", "home-long", "home-min"])
    }

    await suite.test("Home with the note draws, and stays dark in a Light process") { expectSnapshots(suite, ["home-rename-note"]) }

    await suite.test("an Earlier row on Home reads a list as one line") {
        @MainActor func home(_ text: String) -> NSBitmapImageRep {
            let newest = SampleData.entries()[0]
            let list = DictationEntry(
                createdAt: newest.createdAt.addingTimeInterval(-600), rawText: text, finalText: text,
                audioDuration: 1, appName: "Notes")
            let model = HomeModel(
                entries: [newest, list], now: SampleData.now, calendar: SampleData.calendar, locale: SampleData.locale)
            return ViewRenderer.bitmap(
                HomeContent(
                    model: model, hotkeyName: "Left Shift", onCopy: { _ in }, onPasteAgain: { _ in },
                    onOpenHistory: {}
                )
                .environment(\.colorScheme, .dark).background(Theme.windowBase),
                size: CGSize(width: 900, height: 600))
        }
        let list = home("Shopping list:\ngrey card stock\n\ntwo rolls of tape")
        suite.expectEqual(
            ViewRenderer.differingFraction(list, home("Shopping list: grey card stock two rolls of tape")), 0)
        suite.expect(
            ViewRenderer.differingFraction(list, home("Shopping list:")) > 0, "the comparison must be able to fail")
    }

    await suite.test("History draws, and stays dark in a Light process") { expectSnapshots(suite, ["history", "history-no-results"]) }

    await suite.test("a History row does not move when the pointer comes over it") {
        for entry in [SampleData.entries()[1], SampleData.entries()[4]] {  // not pinned, pinned
            @MainActor func row(_ isHovering: Bool) -> some View {
                HistoryRow(
                    entry: entry, isCopied: false, isHovering: isHovering, onCopy: {}, onPaste: {},
                    onTogglePin: {}, onDelete: {}
                )
                .environment(\.colorScheme, .dark)
                .frame(width: 500)
            }
            let heights = [false, true].map { NSHostingView(rootView: row($0)).fittingSize.height }
            suite.expectEqual(heights[0], heights[1], "the row's height")
            // The text, which is everything left of the four buttons.
            let size = CGSize(width: 500, height: 300)
            @MainActor func picture(_ isHovering: Bool, showing x: CGFloat, width: CGFloat) -> NSBitmapImageRep {
                let drawn = row(isHovering).frame(height: size.height, alignment: .top).background(Theme.windowBase)
                return ViewRenderer.bitmap(
                    drawn.offset(x: -x).frame(width: width, alignment: .leading).clipped(),
                    size: CGSize(width: width, height: size.height))
            }
            suite.expectEqual(
                ViewRenderer.differingFraction(
                    picture(false, showing: 0, width: 380), picture(true, showing: 0, width: 380)), 0,
                "the text moved")
            suite.expect(
                ViewRenderer.differingFraction(
                    picture(false, showing: 396, width: 104), picture(true, showing: 396, width: 104)) > 0.001,
                "the buttons should show")
        }
    }

    await suite.test("Words draws, and stays dark in a Light process") { expectSnapshots(suite, ["words", "words-cleanup-off"]) }

    await suite.test("Settings draws, and stays dark in a Light process") {
        expectSnapshots(
            suite,
            [
                "settings-cleanup-off", "settings-on-device", "settings-on-device-unavailable",
                "settings-claude-no-key", "settings-min",
            ])
    }

    await suite.test("Settings stops asking for a key once one is typed") {
        // The note's symbol is the only thing drawn in the warning colour.
        @MainActor func asksForKey(_ typed: String) -> Bool {
            let content = SettingsContent(
                settings: SampleData.settings(.claude),
                status: SettingsStatus(
                    cleanup: nil, onDeviceUnavailableReason: nil, launchAtLogin: true),
                apiKey: .constant(typed), testResult: nil, isTesting: false, onSaveKey: {},
                onTestCleanup: {}, onOpenAppleIntelligence: {}, onSetLaunchAtLogin: { _ in },
                onClearHistory: {}, onSettingsChanged: {})
            let rep = ViewRenderer.bitmap(
                content.environment(\.colorScheme, .dark).background(Theme.windowBase),
                size: CGSize(width: 800, height: 700))
            return (0..<700).contains { y in
                (48..<68).contains { ViewRenderer.isClose(ViewRenderer.hex(rep, x: $0, y: y), Palette.warning, tolerance: 12) }
            }
        }
        suite.expect(asksForKey(""), "no key")
        suite.expect(asksForKey("  \n"), "only spaces, which is what gets trimmed before saving")
        suite.expect(!asksForKey("made-up"), "a key is in the box")
    }

    await suite.test("the setup sheet draws, and stays dark in a Light process") { expectSnapshots(suite, ["setup"]) }

    await suite.test("the setup sheet keeps the screens' padding, 36 at the top and 48 at the sides") {
        let logo = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill(); return true }
        let sheet = SetupContent(
            missing: Permission.allCases, logo: logo, onOpen: { _ in }, onCheckAgain: {}, onDone: {})
        let rep = ViewRenderer.bitmap(sheet, size: CGSize(width: 500, height: 470))
        // The logo fills its 40-point square, which is the first thing in the sheet.
        let down = (0..<470).first { ViewRenderer.hex(rep, x: 68, y: $0) != Palette.windowBase }
        let across = (0..<500).first { ViewRenderer.hex(rep, x: $0, y: 56) != Palette.windowBase }
        suite.expectEqual(down, 36)
        suite.expectEqual(across, 48)
        // The main button ends where the rows do.
        let end = (0..<500).last { x in
            (400..<470).contains { ViewRenderer.hex(rep, x: x, y: $0) != Palette.windowBase }
        }
        suite.expectEqual(end, 451)
    }

    await suite.test("a picture of the pill is as wide as the live pill") {
        guard let snapshot = SnapshotCatalog.all(icon: nil).first(where: { $0.name == "pill-finished" })
        else {
            suite.expect(false, "no snapshot named pill-finished")
            return
        }
        let rep = ViewRenderer.bitmap(snapshot.view, size: snapshot.size)
        // Halfway down the capsule, whose shadow reaches further below than above.
        let room = PillView.shadowRoom
        let y = Int((snapshot.size.height + room.top - room.bottom) / 2)
        let edge = (0..<Int(snapshot.size.width)).filter {
            ViewRenderer.isClose(ViewRenderer.hex(rep, x: $0, y: y), Palette.pillBorder)
        }
        guard let first = edge.first, let last = edge.last else {
            suite.expect(false, "no edge drawn")
            return
        }
        let live = pillFittingSize(.finished("Sent the notes to Kenji.")).width - room.leading - room.trailing
        suite.expect(
            abs(CGFloat(last - first + 1) - live) <= 2, "\(last - first + 1) wide, and the live pill is \(live)")
        suite.expect(abs(first + last + 1 - Int(snapshot.size.width)) <= 2, "centred: \(first) to \(last)")
    }

    await suite.test("the listening pill draws the icon's microphone, then seven bars") {
        guard let snapshot = SnapshotCatalog.all(icon: nil).first(where: { $0.name == "pill-listening" })
        else {
            suite.expect(false, "no snapshot named pill-listening")
            return
        }
        let rep = ViewRenderer.bitmap(snapshot.view, size: snapshot.size)
        let live = pillFittingSize(.listening)
        // Where the capsule's content starts: the pill is centred in the picture.
        let left = (snapshot.size.width - live.width) / 2 + PillView.shadowRoom.leading + 12
        let top = (snapshot.size.height - live.height) / 2 + PillView.shadowRoom.top + 10
        // The middle of the microphone's body, a third of the way down its 20.
        let body = ViewRenderer.hex(rep, x: Int(left + 10), y: Int(top + 7))
        suite.expect(
            ViewRenderer.isClose(body, Palette.pillMic, tolerance: 6),
            String(format: "%06X where the microphone's body should be", body))
        // The cradle curves under the body: on it to the lower right, and
        // nothing where it would be if it curved over.
        let cradle = ViewRenderer.hex(rep, x: Int(left + 14), y: Int(top + 13))
        suite.expect(
            ViewRenderer.isClose(cradle, Palette.pillAccent, tolerance: 10),
            String(format: "%06X where the cradle should be", cradle))
        let above = ViewRenderer.hex(rep, x: Int(left + 14), y: Int(top + 5))
        suite.expect(
            !ViewRenderer.isClose(above, Palette.pillAccent, tolerance: 40),
            String(format: "%06X above the cradle, beside the body", above))
        // Past the microphone, along the middle: each bar is one run of its colour.
        var runs = 0, inBar = false
        for x in Int(left + 24)..<Int(left + 24 + 60) {
            let isBar = ViewRenderer.isClose(
                ViewRenderer.hex(rep, x: x, y: Int(top + 10)), Palette.pillAccent, tolerance: 10)
            if isBar, !inBar { runs += 1 }
            inBar = isBar
        }
        suite.expectEqual(runs, 7, "bars")
    }

    await suite.test("the download bar on the pill is the pill's purple too") {
        guard let snapshot = SnapshotCatalog.all(icon: nil).first(where: { $0.name == "pill-loading" })
        else {
            suite.expect(false, "no snapshot named pill-loading")
            return
        }
        let rep = ViewRenderer.bitmap(snapshot.view, size: snapshot.size)
        let live = pillFittingSize(.preparing(.loading(0.4)))
        let left = (snapshot.size.width - live.width) / 2 + PillView.shadowRoom.leading + 12
        let top = (snapshot.size.height - live.height) / 2 + PillView.shadowRoom.top + 10
        // Ten into the bar, which starts after the microphone and is 40% full.
        let filled = ViewRenderer.hex(rep, x: Int(left + 20 + 9 + 10), y: Int(top + 10))
        suite.expect(
            ViewRenderer.isClose(filled, Palette.pillAccent, tolerance: 6),
            String(format: "%06X in the filled part of the bar", filled))
        let empty = ViewRenderer.hex(rep, x: Int(left + 20 + 9 + 70), y: Int(top + 10))
        suite.expect(
            !ViewRenderer.isClose(empty, Palette.pillAccent, tolerance: 40),
            String(format: "%06X in the empty part of the bar", empty))
        // The rest of the bar is a track, a little lighter than the capsule.
        let capsule = ViewRenderer.hex(rep, x: Int(left + 20 + 9 + 70), y: Int(top + 3))
        suite.expect(
            !ViewRenderer.isClose(empty, capsule, tolerance: 12),
            String(format: "no track: %06X on %06X", empty, capsule))
    }

    await suite.test("the pill draws in every state") {
        expectSnapshots(
            suite,
            [
                "pill-listening", "pill-hands-free", "pill-starting", "pill-transcribing",
                "pill-polishing", "pill-finished", "pill-failed", "pill-loading", "pill-warming",
                "pill-taking-long", "pill-still-getting-ready", "pill-ready",
                "pill-reduce-transparency",
            ])
    }

    await suite.test("the sidebar invites a hold only when one would work, and says what a long wait is") {
        var sidebar = SidebarState(readiness: .ready, hotkeyName: "Left Shift", missing: [], version: "")
        suite.expectEqual(sidebar.statusTitle, "Ready")
        suite.expectEqual(sidebar.statusDetail, "Hold Left Shift to talk")
        sidebar.readiness = .loading(.warming)
        suite.expectEqual(sidebar.statusTitle, "Getting ready…")
        suite.expectEqual(sidebar.statusDetail, "Dictation works once this says Ready.")
        sidebar.readiness = .loading(.loading(0.4))
        suite.expectEqual(sidebar.statusTitle, "Getting ready…")
        suite.expectEqual(sidebar.statusDetail, "Downloading the speech model. Keep Dictate open.")
        sidebar.readiness = .loading(.takingLong)
        suite.expectEqual(sidebar.statusTitle, "Getting ready…")
        suite.expectEqual(
            sidebar.statusDetail,
            "This can take a few minutes. Keep Dictate open.")
        // Nothing is loading, so nothing will turn to Ready by waiting.
        sidebar.readiness = .failed
        suite.expectEqual(sidebar.statusTitle, "Not ready")
        suite.expectEqual(
            sidebar.statusDetail, "The speech model didn't load. Hold Left Shift to try again.")
        // Until the permissions are granted the key does nothing, so it is
        // not offered as the way out.
        sidebar.missing = [.accessibility]
        suite.expectEqual(sidebar.statusDetail, "The speech model didn't load.")
    }

    await suite.test("the window draws the long wait and the failed load in the sidebar without cutting them short") {
        expectSnapshots(suite, ["home-getting-ready", "home-load-failed"])
    }

    await suite.test("the sidebar leaves the version line out when there is no version") {
        suite.expectEqual(SampleData.sidebar().versionLine, "Version 0.4.0")
        suite.expectEqual(SidebarState(readiness: .ready, hotkeyName: "Left Shift", missing: [], version: "").versionLine, nil)
    }
}

/// The brightest pixel of an `InputField` with this text in it. The box and its
/// edge are both darker than any text, so this is the middle of a letter.
@MainActor
private func brightestPixel(inBoxHolding text: String, isSecure: Bool = false) -> UInt32 {
    let size = CGSize(width: 240, height: 30)
    let box = InputField("Illustration", text: .constant(text), isSecure: isSecure)
        .environment(\.colorScheme, .dark)
        .background(Theme.windowBase)
    return brightestPixel(ViewRenderer.bitmap(box, size: size))
}

/// The brightest pixel of a picture, leaving out the columns before `firstColumn`.
@MainActor
private func brightestPixel(_ rep: NSBitmapImageRep, from firstColumn: Int = 0) -> UInt32 {
    guard let pixels = rep.bitmapData else { return 0 }
    var brightest: UInt32 = 0
    var most = -1
    for y in 0..<rep.pixelsHigh {
        for x in firstColumn..<rep.pixelsWide {
            let pixel = pixels + y * rep.bytesPerRow + x * rep.samplesPerPixel
            let sum = Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])
            guard sum > most else { continue }
            most = sum
            brightest = UInt32(pixel[0]) << 16 | UInt32(pixel[1]) << 8 | UInt32(pixel[2])
        }
    }
    return brightest
}

/// The first column, in pixels, with a pixel whose red, green and blue are all
/// above `level`.
@MainActor
private func firstColumn(brighterThan level: UInt8, in rep: NSBitmapImageRep) -> Int? {
    guard let pixels = rep.bitmapData else { return nil }
    return (0..<rep.pixelsWide).first { x in
        (0..<rep.pixelsHigh).contains { y in
            let pixel = pixels + y * rep.bytesPerRow + x * rep.samplesPerPixel
            return (0..<3).allSatisfy { pixel[$0] > level }
        }
    }
}

/// The editable text field AppKit put somewhere under this view.
@MainActor
private func textField(in view: NSView) -> NSTextField? {
    if let field = view as? NSTextField, field.isEditable { return field }
    return view.subviews.lazy.compactMap { textField(in: $0) }.first
}

/// Whether red, green and blue are each at most `allowance` above the limit's.
private func isNoBrighter(_ colour: UInt32, than limit: UInt32, allowance: Int) -> Bool {
    [16, 8, 0].allSatisfy { shift in
        Int((colour >> shift) & 0xFF) <= Int((limit >> shift) & 0xFF) + allowance
    }
}

/// Fails unless each name is in the catalog and its picture has no problems.
@MainActor
func expectSnapshots(_ suite: TestSuite, _ names: [String]) {
    let catalog = SnapshotCatalog.all(icon: NSImage(contentsOfFile: "Resources/AppIcon.icns"))
    for name in names {
        guard let snapshot = catalog.first(where: { $0.name == name }) else {
            suite.expect(false, "no snapshot named \(name)")
            continue
        }
        for problem in problems(drawing: snapshot) { suite.expect(false, problem) }
    }
}

/// What is wrong with a picture, if anything: it must draw at twice its stated
/// size, show something, and draw the same pixels in a Light process as in a
/// Dark one.
@MainActor
private func problems(drawing snapshot: Snapshot) -> [String] {
    let name = snapshot.name
    let dark = ViewRenderer.bitmap(snapshot.view, size: snapshot.size, process: .dark)
    let light = ViewRenderer.bitmap(snapshot.view, size: snapshot.size, process: .light)
    var problems: [String] = []

    let expected = (Int(snapshot.size.width) * 2, Int(snapshot.size.height) * 2)
    if (dark.pixelsWide, dark.pixelsHigh) != expected {
        problems.append("\(name) is \(dark.pixelsWide) x \(dark.pixelsHigh), not \(expected)")
    }
    if isOneColour(dark) || isOneColour(light) {
        problems.append("\(name) is one flat colour")
    }
    let differing = ViewRenderer.differingFraction(dark, light)
    if differing >= 0.002 {
        problems.append("\(name) changes in a Light process: \(differing) of its pixels")
    }
    return problems
}

/// Whether every pixel is the same, as when a view draws nothing but its background.
private func isOneColour(_ rep: NSBitmapImageRep) -> Bool {
    guard let pixels = rep.bitmapData else { return true }
    let samples = rep.samplesPerPixel
    for y in 0..<rep.pixelsHigh {
        let row = pixels + y * rep.bytesPerRow
        for index in 0..<rep.pixelsWide * samples where row[index] != pixels[index % samples] {
            return false
        }
    }
    return true
}
