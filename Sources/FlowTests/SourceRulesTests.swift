import Foundation

@testable import FlowKit

@MainActor func registerSourceRulesTests(_ suite: TestSuite) async {
    let kit = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("FlowKit")
    func swiftFiles(_ folder: URL) -> [URL] {
        (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "swift" } }
    func read(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }

    await suite.test("the scanners catch what they are for") {
        suite.expectEqual(oldNameViolations(in: "let a = \"Quit Flow\"\nlet b = \"Free Flow needs\"").count, 2)
        suite.expectEqual(oldNameViolations(in: "// \"Flow\" is fine here\nlet c = base.appendingPathComponent(\"Flow\", isDirectory: true)\nlet d = \"like Wispr Flow\"\nimport FlowKit").count, 0)
        suite.expectEqual(oldNameViolations(in: "let n = \"Flow is now \\(AppInfo.name). If Flow was in your Dock\"").count, 0)
        suite.expectEqual(oldNameViolations(in: "Text(\"Flow is now ready\")"), ["Flow is now ready"])
        suite.expectEqual(oldNameViolations(in: "Text(\"Flow is now \\(AppInfo.name). Quit Flow\")").count, 1)
        suite.expectEqual(oldNameViolations(in: "window.title = \"Flow\"").count, 1)
        suite.expectEqual(oldNameViolations(in: "Text(\"Flow\")").count, 1)
        suite.expectEqual(typeRuleViolations(in: "Text(a).font(.title).bold()\nText(b).font(.system(size: 12, weight: .semibold))").count, 4)
        suite.expectEqual(typeRuleViolations(in: "Text(a).font(Theme.ui(13, weight: .medium))\nImage(systemName: s).font(Theme.symbol(15))").count, 0)
    }
    await suite.test("the name scanner keeps its place in blocks, comments, escapes and nested strings") {
        func found(_ lines: String...) -> [String] { oldNameViolations(in: lines.joined(separator: "\n")) }
        // A block, on its own lines or all on one, and what comes after it.
        suite.expectEqual(found(#"let a = """"#, "  Quit Flow", "  now", #"  """"#, #"Text("Open Flow")"#), ["  Quit Flow", "Open Flow"])
        suite.expectEqual(
            found(#"let a = """"#, "  one", #"  """ + """"#, "  Quit Flow", #"  """"#, #"Text("Open Flow")"#),
            ["  Quit Flow", "Open Flow"])
        suite.expectEqual(found(#"let a = 1 // not a """ block"#, #"Text("Open Flow")"#, "let flow = Flow.self"), ["Open Flow"])
        suite.expectEqual(found(#"let a = """"#, #"  say "Flow" aloud // not a comment"#, #"  """"#).count, 1)
        // Escapes, raw strings, and strings inside strings.
        suite.expectEqual(found(#"Text("say \"hi\" to Flow")"#).count, 1)
        suite.expectEqual(found(##"let a = #"Flow\"#"##), ["Flow\\"])
        suite.expectEqual(found(##"let a = #"a "quoted" Flow"#"##).count, 1)
        suite.expectEqual(found(#"Text("a \(b ? "Quit Flow" : "c") d")"#), ["Quit Flow"])
        suite.expectEqual(found(#"Text("\(flow.map { Flow($0) }) ok")"#), [])
        suite.expectEqual(found(#"let a = "Quit Flow"#, "let b = 1"), ["Quit Flow"])  // never closed
        // Comments hold no strings, and excuse none.
        suite.expectEqual(found(#"let a = 1 // "Quit Flow""#, #"/* "Quit Flow" "#, #""Flow" */ let b = 2"#), [])
        suite.expectEqual(found(#"Text("Flow") // like .appendingPathComponent("Flow""#), ["Flow"])
        suite.expectEqual(found(#"Text("https://example.com/Flow")"#).count, 1)
    }
    await suite.test("the type scanner catches every way round Theme") {
        func count(_ source: String) -> Int { typeRuleViolations(in: source).count }
        suite.expectEqual(count("Text(a).font(Theme.ui(13).weight(.semibold))"), 1)
        suite.expectEqual(count("Text(a).bold(isOn)"), 1)
        suite.expectEqual(count("Text(a).fontDesign(.serif)"), 1)
        suite.expectEqual(count("view.environment(\\.font, .title)"), 1)
        suite.expectEqual(count("Text(a).font(\n    .title\n)"), 1)
        suite.expectEqual(count("Text(a).font(\n    Theme.ui(13)\n)"), 0)
    }
    await suite.test("no string in the app still says Flow") {
        let found = swiftFiles(kit).flatMap { url in oldNameViolations(in: read(url)).map { "\(url.lastPathComponent): \($0)" } }
        suite.expectEqual(found, [])
    }
    await suite.test("all text is Avenir Next in Regular or Medium") {
        let found = swiftFiles(kit.appendingPathComponent("UI")).filter { $0.lastPathComponent != "Theme.swift" }
            .flatMap { url in typeRuleViolations(in: read(url)).map { "\(url.lastPathComponent): \($0)" } }
        suite.expectEqual(found, [])
    }
    await suite.test("the plain views read nothing live") {
        let banned = ["KeychainStore", "SMAppService", "CleanupStatus.read", "AppleFormatter", "EffectiveCleanup.resolve",
                      "Permissions.", "NSPasteboard.general", "HistoryStore", "DictationController",
                      // The live views that feed these.
                      "HomeView.", "HistoryListView.", "WordsView.", "SettingsView.", "DashboardView.", "OverlayView."]
        for name in ["Components", "WindowLayout", "HomeContent", "HistoryContent", "WordsContent", "SettingsContent", "SetupContent", "PillView"] {
            let text = read(kit.appendingPathComponent("UI/\(name).swift"))
            suite.expect(!text.isEmpty, "\(name).swift should exist")
            for word in banned { suite.expect(!text.contains(word), "\(name).swift names \(word)") }
        }
    }
    await suite.test("the fixes control is one button, worded once") {
        suite.expectEqual(FixesButton.title(count: 1, isShowing: false), "1 fix")
        suite.expectEqual(FixesButton.title(count: 2, isShowing: false), "2 fixes")
        suite.expectEqual(FixesButton.title(count: 2, isShowing: true), "Hide changes")
        let files = swiftFiles(kit).map { (name: $0.lastPathComponent, text: read($0)) }.sorted { $0.name < $1.name }
        func naming(_ text: String) -> [String] { files.filter { $0.text.contains(text) }.map(\.name) }
        suite.expectEqual(naming("\"Hide changes\""), ["Components.swift"])
        suite.expectEqual(naming("FixesButton("), ["HistoryContent.swift", "HomeContent.swift"])
    }
    await suite.test("the note about a missing on-device model reads right after every reason") {
        suite.expectEqual(SettingsContent.fallbackDetail(reason: "This Mac doesn't support Apple Intelligence."),
            "This Mac doesn't support Apple Intelligence. For now, Dictate falls back to basic local cleanup.")
        // The picture of it uses a reason the app really gives.
        let catalog = read(kit.deletingLastPathComponent().appendingPathComponent("FlowPreviews/SnapshotCatalog.swift"))
        let sample = catalog.firstMatch(of: /unavailableReason: (".+?")/).map { String($0.1) } ?? "none"
        suite.expect(read(kit.appendingPathComponent("Formatting/AppleFormatter.swift")).contains("return \(sample)"), sample)
    }
    await suite.test("the key box is called API key, not by its hint") {
        let text = read(kit.appendingPathComponent("UI/SettingsContent.swift"))
        let box = text.firstMatch(of: /InputField\([^)]*\)/).map { String($0.0) } ?? "no box"
        suite.expect(box.contains("\"sk-ant-…\"") && box.contains("accessibilityLabel: \"API key\""), box)
    }
    await suite.test("clearing history asks first") {
        suite.expectEqual(ClearHistoryWording.open, "Clear history…")
        suite.expectEqual(ClearHistoryWording.title, "Clear history?")
        suite.expectEqual(ClearHistoryWording.message, "Pinned dictations stay.")
        suite.expectEqual(ClearHistoryWording.confirm, "Clear history")
        suite.expectEqual(ClearHistoryWording.cancel, "Cancel")
        // A dialog can't be opened here, so this reads the source: besides being
        // stored, the action is named once, by the button inside the dialog.
        let text = read(kit.appendingPathComponent("UI/SettingsContent.swift"))
        let uses = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains("onClearHistory") && !$0.hasPrefix("private let") && !$0.hasPrefix("onClearHistory:") && !$0.hasPrefix("self.") }
        suite.expectEqual(uses, ["Button(ClearHistoryWording.confirm, role: .destructive, action: onClearHistory)"])
        let dialog = text.range(of: ".confirmationDialog(")
        suite.expect(dialog != nil, "no dialog")
        if let dialog, let use = text.range(of: "action: onClearHistory)") {
            suite.expect(dialog.upperBound < use.lowerBound, "the action belongs to the dialog")
        }
    }
    await suite.test("a History button takes clicks exactly when it is shown") {
        // A click can't be sent to a window that isn't on screen, so this reads
        // the source: one rule sets both, and all four buttons go through it.
        let text = read(kit.appendingPathComponent("UI/HistoryContent.swift"))
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        suite.expectEqual(
            lines.filter { $0.contains(".opacity(") || $0.contains(".allowsHitTesting(") },
            [".opacity(isShown ? 1 : 0.001)", ".allowsHitTesting(isShown)"])
        suite.expectEqual(lines.filter { $0.hasPrefix("let isShown") }, ["let isShown = Self.shows("])
        suite.expectEqual(text.matches(of: /place\(\s*\.(pin|paste|delete|copy),\s*IconButton\(/).map { String($0.1) }, ["pin", "paste", "delete", "copy"])
        suite.expectEqual(text.matches(of: /IconButton\(/).count, 4, "a button that goes round the rule")
    }
    await suite.test("the old look is gone") {
        let all = swiftFiles(kit).map(read).joined(separator: "\n")
        for word in ["Theme.violet", "Theme.indigo", "Theme.orchid", "Theme.glow", "brandGradient", "BrandMark", "SectionLabel",
                     "ChipFlowLayout", "struct Card", "NavigationSplitView", ".searchable(", "Dashboard…"] {
            suite.expect(!all.contains(word), "still present: \(word)")
        }
    }
}

// MARK: - Scanners

/// Text inside string literals that still spells the old name. Comments don't
/// count. A `"""` block is reported line by line.
///
/// Matched with its capital F, so the bundle ID never counts. Four things may
/// stay: exactly "Flow" where it names the data folder, straight after
/// `.appendingPathComponent(`, exactly "FlowDashboard3" (the window's saved-size
/// name), "Wispr Flow", another product, and the one-time note about the new
/// name: it begins "Flow is now " and the new name from code, and may go on to say
/// "If Flow was in your Dock". "Flow" on its own anywhere else is reported.
func oldNameViolations(in source: String) -> [String] {
    stringLiterals(in: source).filter { literal in
        switch literal.text {
        case "Flow": return !literal.before.hasSuffix(".appendingPathComponent(")
        case "FlowDashboard3": return false
        case let text where text.hasPrefix(#"Flow is now \(…)"#):
            return text.dropFirst("Flow".count).replacingOccurrences(of: "If Flow was in your Dock", with: "").contains("Flow")
        default: return literal.text.replacingOccurrences(of: "Wispr Flow", with: "").contains("Flow")
        }
    }
    .map(\.text)
}

/// Every way of setting type that goes around `Theme`: another font, or a
/// weight the app doesn't use. Each is reported with the line it is on, so a
/// line that breaks two rules is listed twice.
func typeRuleViolations(in source: String) -> [String] {
    let patterns = [
        #"\.font\((?!\s*Theme\.(ui|symbol)\()"#,
        #"\.bold\("#,
        #"\.fontWeight\("#,
        #"\.weight\("#,
        #"\.fontDesign\("#,
        #"\\\.font\b"#,
        #"weight:\s*\.(semibold|bold|heavy|black)\b"#,
    ]
    return patterns.flatMap { pattern in
        var found: [String] = []
        var rest = source.startIndex..<source.endIndex
        while let match = source.range(of: pattern, options: .regularExpression, range: rest) {
            found.append(source[source.lineRange(for: match)].trimmingCharacters(in: .whitespacesAndNewlines))
            rest = match.upperBound..<source.endIndex
        }
        return found
    }
}

/// A string literal that has been opened and not yet closed.
private struct OpenLiteral {
    /// What closes it: one quote or three, and a raw string's `#`s.
    let close: String
    /// What an escape starts with: a backslash, and a raw string's `#`s.
    let escape: String
    /// The code before it on its line.
    let before: String
    var text = ""
    /// The open brackets of an interpolation, or 0 while reading text.
    var depth = 0
    var isBlock: Bool { close.hasPrefix("\"\"\"") }
}

/// Each literal with the code before it on its line, including any literal
/// inside another's `\(…)`. What an interpolation holds is code, so the outer
/// literal shows it only as `\(…)`. A block gives each of its lines.
///
/// A string still open at the end of its line is returned as it stands, so one
/// that was misread is still looked at, and costs no more than its own line.
private func stringLiterals(in source: String) -> [(text: String, before: String)] {
    var found: [(text: String, before: String)] = []
    var open: [OpenLiteral] = []  // outermost first
    var commentDepth = 0
    for line in source.components(separatedBy: .newlines) {
        var code = ""
        var rest = Substring(line)
        func take(_ prefix: String) -> Bool {
            guard rest.hasPrefix(prefix) else { return false }
            rest = rest.dropFirst(prefix.count)
            return true
        }
        while !rest.isEmpty {
            if commentDepth > 0 {
                if take("*/") { commentDepth -= 1 } else if take("/*") { commentDepth += 1 } else { rest.removeFirst() }
            } else if let last = open.indices.last, open[last].depth == 0 {
                if take(open[last].close) {
                    let literal = open.removeLast()
                    found.append((literal.text, literal.before))
                } else if take(open[last].escape + "(") {
                    open[last].text += "\\(…)"
                    open[last].depth = 1
                } else if take(open[last].escape) {
                    open[last].text += "\\" + String(rest.prefix(1))
                    rest = rest.dropFirst()
                } else {
                    open[last].text.append(rest.removeFirst())
                }
            } else if take("//") {
                rest = ""
            } else if take("/*") {
                commentDepth = 1
            } else if let start = rest.prefixMatch(of: /(#*)("""|")/) {
                let hashes = String(start.1)
                open.append(OpenLiteral(close: start.2 + hashes, escape: "\\" + hashes, before: code))
                code += start.0
                rest = rest[start.range.upperBound...]
            } else {
                let character = rest.removeFirst()
                code.append(character)
                if let last = open.indices.last {
                    if character == "(" { open[last].depth += 1 }
                    if character == ")" { open[last].depth -= 1 }
                }
            }
        }
        // Only a block goes on to the next line.
        while let last = open.last, !last.isBlock {
            found.append((last.text, last.before))
            open.removeLast()
        }
        if let last = open.indices.last, open[last].depth == 0 {
            found.append((open[last].text, ""))
            open[last].text = ""
        }
    }
    return found
}
