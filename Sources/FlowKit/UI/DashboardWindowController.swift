import AppKit
import SwiftUI

/// Owns the dashboard window. Unlike the overlay, this one *is* allowed to take
/// focus — it's a normal window the user interacts with.
@MainActor
final class DashboardWindowController {

    /// Where macOS keeps the window's size and place. A new name when the size
    /// it opens at changes, or a Mac that saved the old one would keep it.
    static let autosaveName = "FlowDashboard3"

    private static let openingSize = NSSize(width: 1120, height: 700)

    private var window: NSWindow?
    private let history: HistoryStore
    private let settings: Settings
    private let dictation: DictationController
    private let actions: EntryActions
    private let renameNote: RenameNoteModel
    private let onSettingsChanged: () -> Void

    init(
        history: HistoryStore,
        settings: Settings,
        dictation: DictationController,
        actions: EntryActions,
        renameNote: RenameNoteModel,
        onSettingsChanged: @escaping () -> Void
    ) {
        self.history = history
        self.settings = settings
        self.dictation = dictation
        self.actions = actions
        self.renameNote = renameNote
        self.onSettingsChanged = onSettingsChanged
    }

    /// The window with this view in it, where it was last left, or in the middle
    /// of the screen the first time.
    static func makeWindow(_ view: some View, autosaveName: String = autosaveName) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: openingSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        setContent(view, of: window)
        configure(window)
        // Named only once it is in place, or centring it would be saved.
        if !window.setFrameUsingName(autosaveName) { window.center() }
        window.setFrameAutosaveName(autosaveName)
        window.isReleasedWhenClosed = false
        return window
    }

    /// Everything about the window that isn't in the view: its size, and a title
    /// bar that is there but not seen, over the app's own dark background.
    private static func configure(_ window: NSWindow) {
        window.setContentSize(openingSize)
        window.contentMinSize = NSSize(width: 780, height: 560)
        window.title = AppInfo.name
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.nsColor(Palette.windowBase)
        window.appearance = NSAppearance(named: .darkAqua)
        window.toolbar = nil
    }

    /// Puts the view in the window, all of it: the view runs under the title
    /// bar. Were the title bar kept clear of it, its height would be added to
    /// the window's minimum.
    private static func setContent(_ view: some View, of window: NSWindow) {
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        window.contentView = host
    }

    func show() {
        if window == nil {
            let view = DashboardView(
                history: history,
                settings: settings,
                dictation: dictation,
                actions: actions,
                renameNote: renameNote,
                onSettingsChanged: onSettingsChanged
            )

            window = Self.makeWindow(view)
        }

        // We're an accessory app, so we have to ask for activation explicitly.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
