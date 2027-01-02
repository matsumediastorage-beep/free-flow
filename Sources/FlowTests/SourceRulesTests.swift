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
        suite.expectEqual(oldNameViolations(in: "window.title = \"Flow\"").count, 1)
        suite.expectEqual(oldNameViolations(in: "Text(\"Flow\")").count, 1)
        suite.expectEqual(typeRuleViolations(in: "Text(a).font(.title).bold()\nText(b).font(.system(size: 12, weight: .semibold))").count, 4)
        suite.expectEqual(typeRuleViolations(in: "Text(a).font(Theme.ui(13, weight: .medium))\nImage(systemName: s).font(Theme.symbol(15))").count, 0)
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
    await suite.test("the old look is gone") {
        let all = swiftFiles(kit).map(read).joined(separator: "\n")
        for word in ["Theme.violet", "Theme.indigo", "Theme.orchid", "Theme.glow", "brandGradient", "BrandMark", "SectionLabel",
                     "ChipFlowLayout", "struct Card", "NavigationSplitView", ".searchable(", "Dashboard…"] {
            suite.expect(!all.contains(word), "still present: \(word)")
        }
    }
}

// MARK: - Scanners

/// Text inside string literals that still spells the old name. Skips lines that
/// start with `//`. A literal is the text between double quotes on one line, or
/// any line inside a `"""` block.
///
/// Matched with its capital F, so the bundle ID never counts. Three things may
/// stay: exactly "Flow" on a line that names the data folder with
/// `.appendingPathComponent("Flow"`, exactly "FlowDashboard3" (the window's
/// saved-size name), and "Wispr Flow", another product. "Flow" on its own
/// anywhere else is reported.
func oldNameViolations(in source: String) -> [String] {
    stringLiterals(in: source).filter { literal in
        switch literal.text {
        case "Flow": return !literal.line.contains(".appendingPathComponent(\"Flow\"")
        case "FlowDashboard3": return false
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
        #"\.bold\(\)"#,
        #"\.fontWeight\("#,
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

/// Each literal with the whole line it is on.
private func stringLiterals(in source: String) -> [(text: String, line: String)] {
    var found: [(text: String, line: String)] = []
    var inBlock = false
    for line in source.components(separatedBy: .newlines) {
        if !inBlock, line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
        guard let quotes = line.range(of: "\"\"\"") else {
            found += (inBlock ? [line] : literals(onLine: line)).map { ($0, line) }
            continue
        }
        // Only the code side of the quotes can hold a one-line literal.
        let code = String(inBlock ? line[quotes.upperBound...] : line[..<quotes.lowerBound])
        found += literals(onLine: code).map { ($0, line) }
        inBlock.toggle()
    }
    return found
}

/// The one-line literals in a line of code, including any inside another's
/// `\(…)`. What an interpolation holds is code, so the outer literal shows it
/// only as `\(…)`.
private func literals(onLine line: String) -> [String] {
    var found: [String] = []
    /// The literals not yet closed, outermost first. `depth` counts the open
    /// brackets of an interpolation, and is 0 while reading text.
    var open: [(text: String, depth: Int)] = []
    var characters = line.makeIterator()
    var previous: Character?
    while let character = characters.next() {
        defer { previous = character }
        if let last = open.indices.last, open[last].depth == 0 {
            switch character {
            case "\\":
                let escaped = characters.next()
                if escaped == "(" {
                    open[last].text += "\\(…)"
                    open[last].depth = 1
                } else if let escaped {
                    open[last].text += "\\\(escaped)"
                }
            case "\"": found.append(open.removeLast().text)
            default: open[last].text.append(character)
            }
        } else if character == "\"" {
            open.append(("", 0))
        } else if let last = open.indices.last {
            if character == "(" { open[last].depth += 1 }
            if character == ")" { open[last].depth -= 1 }
        } else if character == "/", previous == "/" {
            break  // the rest is a comment
        }
    }
    return found
}
