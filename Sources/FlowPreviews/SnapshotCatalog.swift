import AppKit
import SwiftUI

@testable import FlowKit

/// One screen, in one state, to draw as a picture.
struct Snapshot {
    let name: String
    /// In points; the picture is twice this in pixels.
    let size: CGSize
    let view: AnyView
}

/// Every picture there is. The tests check each one and `FlowSnapshots` writes
/// them out.
@MainActor
enum SnapshotCatalog {
    /// `icon` is the app icon, for the screens that show the logo.
    static func all(icon: NSImage?) -> [Snapshot] {
        var unfinished = SampleData.sidebar(missing: [.accessibility, .microphone])
        unfinished.logo = icon
        return [
            Snapshot(
                name: "components", size: CGSize(width: 600, height: 400),
                view: AnyView(ComponentSheet(icon: icon).environment(\.colorScheme, .dark))),
            Snapshot(
                name: "sidebar-finish-setup", size: CGSize(width: 1120, height: 700),
                view: AnyView(
                    WindowLayout(
                        sidebar: unfinished, selection: .constant(.home), onFinishSetup: {}
                    ) { Color.clear })),
            home("home", entries: SampleData.entries(), icon: icon),
            home("home-empty", entries: [], icon: icon),
            home("home-long", entries: awkward, icon: icon),
            home(
                "home-min", entries: SampleData.entries(), icon: icon,
                size: CGSize(width: 780, height: 560)),
            home(
                "home-rename-note", entries: SampleData.entries(), icon: icon,
                note: RenameNote(offersLaunchAtLogin: true)),
            home(
                "home-getting-ready", entries: SampleData.entries(), icon: icon,
                readiness: .loading(.takingLong)),
            home("home-load-failed", entries: SampleData.entries(), icon: icon, readiness: .failed),
            history("history", icon: icon),
            history("history-no-results", query: "zebra", icon: icon),
            words("words", notice: nil, icon: icon),
            words("words-cleanup-off", notice: WordsNotice.text(for: .off), icon: icon),
            settings("settings-cleanup-off", .off, icon: icon),
            settings(
                "settings-on-device", .onDevice, cleanup: SampleData.cleanupStatus, icon: icon),
            settings(
                "settings-on-device-unavailable", .onDevice,
                unavailableReason: "Apple Intelligence is switched off. Turn it on in System Settings.", icon: icon),
            settings("settings-claude-no-key", .claude, icon: icon),
            settings(
                "settings-min", .onDevice, cleanup: SampleData.cleanupStatus, icon: icon,
                size: CGSize(width: 780, height: 560)),
            Snapshot(
                name: "setup", size: CGSize(width: 500, height: 470),
                view: AnyView(
                    SetupContent(
                        missing: Permission.allCases, logo: icon, onOpen: { _ in },
                        onCheckAgain: {}, onDone: {}))),
            pill("pill-listening", .listening, level: 0.6),
            pill("pill-hands-free", .listening, level: 0.6, handsFree: true),
            pill("pill-starting", .starting),
            pill("pill-transcribing", .transcribing),
            pill("pill-polishing", .polishing),
            pill("pill-finished", .finished("Sent the notes to Kenji.")),
            pill("pill-failed", .failed(DictationController.copiedOnlyMessage)),
            pill("pill-loading", .preparing(.loading(0.4))),
            pill("pill-warming", .preparing(.warming)),
            pill("pill-taking-long", .preparing(.takingLong)),
            pill("pill-still-getting-ready", .failed(SetupCopy.stillGettingReady(long: true))),
            pill("pill-ready", .finished(SetupCopy.ready(hotkeyName: "Left Shift"))),
            pill(
                "pill-reduce-transparency", .listening, level: 0.6, reduceTransparency: true),
        ]
    }

    /// Home in the whole window.
    private static func home(
        _ name: String, entries: [DictationEntry], icon: NSImage?,
        size: CGSize = CGSize(width: 1120, height: 700), note: RenameNote? = nil,
        readiness: Readiness = .ready
    ) -> Snapshot {
        var sidebar = SampleData.sidebar()
        sidebar.logo = icon
        sidebar.readiness = readiness
        let model = HomeModel(
            entries: entries, now: SampleData.now, calendar: SampleData.calendar,
            locale: SampleData.locale)
        return Snapshot(
            name: name, size: size,
            view: AnyView(
                WindowLayout(sidebar: sidebar, selection: .constant(.home), onFinishSetup: {}) {
                    HomeContent(
                        model: model, hotkeyName: sidebar.hotkeyName, onCopy: { _ in },
                        onPasteAgain: { _ in }, onOpenHistory: {}, note: note)
                }))
    }

    /// History in the whole window, with every sample dictation to search.
    private static func history(_ name: String, query: String = "", icon: NSImage?) -> Snapshot {
        var sidebar = SampleData.sidebar()
        sidebar.logo = icon
        let groups = HistoryGrouping.groups(
            entries: SampleData.entries(), query: query, now: SampleData.now,
            calendar: SampleData.calendar, locale: SampleData.locale)
        return Snapshot(
            name: name, size: CGSize(width: 1120, height: 700),
            view: AnyView(
                WindowLayout(sidebar: sidebar, selection: .constant(.history), onFinishSetup: {}) {
                    HistoryContent(
                        isEmpty: false, groups: groups, query: .constant(query), copiedID: nil,
                        onCopy: { _ in }, onPaste: { _ in }, onTogglePin: { _ in },
                        onDelete: { _ in })
                }
                .environment(\.calendar, SampleData.calendar)
                .environment(\.locale, SampleData.locale)))
    }

    /// Words in the whole window, with nothing typed in the add field.
    private static func words(_ name: String, notice: String?, icon: NSImage?) -> Snapshot {
        var sidebar = SampleData.sidebar()
        sidebar.logo = icon
        return Snapshot(
            name: name, size: CGSize(width: 1120, height: 700),
            view: AnyView(
                WindowLayout(sidebar: sidebar, selection: .constant(.words), onFinishSetup: {}) {
                    WordsContent(
                        words: SampleData.words, draft: .constant(""), notice: notice, onAdd: {},
                        onRemove: { _ in }, onOpenSettings: {})
                }))
    }

    /// Settings in the whole window, with no API key saved.
    private static func settings(
        _ name: String, _ engine: CleanupEngine, cleanup: CleanupStatus? = nil,
        unavailableReason: String? = nil, icon: NSImage?,
        size: CGSize = CGSize(width: 1120, height: 700)
    ) -> Snapshot {
        var sidebar = SampleData.sidebar()
        sidebar.logo = icon
        let status = SettingsStatus(
            cleanup: cleanup, onDeviceUnavailableReason: unavailableReason, launchAtLogin: true)
        return Snapshot(
            name: name, size: size,
            view: AnyView(
                WindowLayout(sidebar: sidebar, selection: .constant(.settings), onFinishSetup: {}) {
                    SettingsContent(
                        settings: SampleData.settings(engine), status: status,
                        apiKey: .constant(""), testResult: nil, isTesting: false, onSaveKey: {},
                        onTestCleanup: {}, onOpenAppleIntelligence: {}, onSetLaunchAtLogin: { _ in },
                        onClearHistory: {}, onSettingsChanged: {})
                }
                .environment(\.calendar, SampleData.calendar)
                .environment(\.locale, SampleData.locale)))
    }

    /// The pill over a mid-grey, wide enough for the longest message and its
    /// shadow, at the size it would like to be, which is the size the floating
    /// panel gives it. The glass behind it does not show in a picture.
    private static func pill(
        _ name: String, _ state: DictationState, level: Float = 0, handsFree: Bool = false,
        reduceTransparency: Bool = false
    ) -> Snapshot {
        Snapshot(
            name: name, size: CGSize(width: 760, height: 170),
            view: AnyView(
                PillView(
                    state: state, level: level, handsFree: handsFree,
                    reduceTransparency: reduceTransparency, reduceMotion: true
                )
                .fixedSize()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(white: 0.33))))
    }

    /// The sample dictations, with text that is hard to fit: far too much in
    /// the newest one, then line breaks, then 299 characters with no spaces.
    private static var awkward: [DictationEntry] {
        let entries = SampleData.entries()
        let texts = [
            SampleData.longText,
            "Shopping list:\ngrey card stock\ntwo rolls of tape\nthe long extension lead\nspare bulbs for the corner room\n\nAsk Hana about the lamps.",
            String(repeating: "Shimokitazawa", count: 23),
        ]
        return zip(entries, texts).map(replacingText) + entries.dropFirst(texts.count)
    }

    private static func replacingText(of entry: DictationEntry, with text: String) -> DictationEntry {
        DictationEntry(
            id: entry.id, createdAt: entry.createdAt, rawText: text, finalText: text,
            audioDuration: entry.audioDuration, appName: entry.appName)
    }
}

/// Every shared piece on one sheet.
private struct ComponentSheet: View {
    let icon: NSImage?

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            pieces.frame(width: 260, alignment: .leading)
            settings
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.windowBase)
    }

    private var pieces: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                AppLogo(size: 28, image: icon)
                KeyCap("Right Option")
            }
            HStack(spacing: 8) {
                Button {} label: { Label("Copy", systemImage: "doc.on.doc") }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Paste again") {}.buttonStyle(SecondaryButtonStyle())
            }
            HStack(spacing: 8) {
                Button {} label: { Label("Copy", systemImage: "doc.on.doc") }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Paste again") {}.buttonStyle(SecondaryButtonStyle())
            }
            .disabled(true)
            Button("See all in History") {}.buttonStyle(QuietButtonStyle())
            HStack(spacing: 2) {
                IconButton(systemName: "doc.on.doc", help: "Copy") {}
                IconButton(systemName: "checkmark", help: "Copied", isActive: true) {}
                IconButton(systemName: "trash", help: "Delete", isDestructive: true) {}
            }
            Hairline()
            DiffText(
                raw: "I moved the super base keys out of the client.",
                final: "I moved the Supabase keys out of the client."
            )
            .font(Theme.ui(13))
            .foregroundStyle(Theme.textPrimary)
        }
    }

    private var settings: some View {
        SettingsSection("Dictation", footer: "Small print under the last row.") {
            SettingsRow("Dictation key") { KeyCap("Fn") }
            SettingsRow("History", detail: "Kept on this Mac only.") {
                Button("Clear") {}.buttonStyle(SecondaryButtonStyle())
            }
            Callout(
                symbol: "info.circle", tone: .info, title: "Good to know",
                detail: "A note long enough to need a second line in this column.")
            Callout(
                symbol: "checkmark.circle", tone: .good, title: "Ready",
                detail: "Nothing leaves this Mac.")
            Callout(
                symbol: "exclamationmark.triangle", tone: .warning, title: "No key yet",
                detail: "Cleanup is off until you add one."
            ) {
                Button("Add a key") {}.buttonStyle(SecondaryButtonStyle())
            }
        }
    }
}
