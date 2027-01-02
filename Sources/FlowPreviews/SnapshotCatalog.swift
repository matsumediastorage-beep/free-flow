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
            home("home-long", entries: longFirst, icon: icon),
            home(
                "home-min", entries: SampleData.entries(), icon: icon,
                size: CGSize(width: 780, height: 560)),
        ]
    }

    /// Home in the whole window.
    private static func home(
        _ name: String, entries: [DictationEntry], icon: NSImage?,
        size: CGSize = CGSize(width: 1120, height: 700)
    ) -> Snapshot {
        var sidebar = SampleData.sidebar()
        sidebar.logo = icon
        let model = HomeModel(
            entries: entries, now: SampleData.now, calendar: SampleData.calendar,
            locale: SampleData.locale)
        return Snapshot(
            name: name, size: size,
            view: AnyView(
                WindowLayout(sidebar: sidebar, selection: .constant(.home), onFinishSetup: {}) {
                    HomeContent(
                        model: model, hotkeyName: sidebar.hotkeyName, onCopy: { _ in },
                        onPasteAgain: { _ in }, onOpenHistory: {})
                }))
    }

    /// The sample dictations, with far more text in the newest one.
    private static var longFirst: [DictationEntry] {
        let entries = SampleData.entries()
        let newest = entries[0]
        let long = DictationEntry(
            id: newest.id, createdAt: newest.createdAt, rawText: SampleData.longText,
            finalText: SampleData.longText, audioDuration: newest.audioDuration,
            appName: newest.appName)
        return [long] + entries.dropFirst()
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
