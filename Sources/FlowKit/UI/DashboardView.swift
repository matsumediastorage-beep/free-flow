import SwiftUI

/// The live window: the frame, and whichever screen the sidebar has picked.
struct DashboardView: View {
    let history: HistoryStore
    let settings: Settings
    let dictation: DictationController
    let actions: EntryActions
    let renameNote: RenameNoteModel
    let onSettingsChanged: () -> Void

    @State private var selection: Panel = .home
    @State private var missingPermissions = Permissions.missing
    @State private var openSetup = false

    var body: some View {
        WindowLayout(
            sidebar: SidebarState(
                isReady: dictation.isEngineReady, hotkeyName: dictation.hotkeyName,
                missing: missingPermissions, version: AppInfo.version),
            selection: $selection,
            onFinishSetup: { openSetup = true }
        ) {
            detail
        }
        .frame(minWidth: 780, minHeight: 560)
        .onAppear(perform: refresh)
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            refresh()
        }
        .sheet(isPresented: $openSetup) {
            SetupSheet(missing: missingPermissions, onRefresh: refresh) {
                openSetup = false
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .home:
            HomeView(
                history: history,
                dictation: dictation,
                actions: actions,
                renameNote: renameNote,
                onOpenHistory: { selection = .history }
            )
        case .history:
            HistoryListView(history: history, actions: actions)
        case .words:
            WordsView(settings: settings, onOpenSettings: { selection = .settings })
        case .settings:
            SettingsView(
                settings: settings,
                history: history,
                onSettingsChanged: onSettingsChanged
            )
        }
    }

    private func refresh() {
        missingPermissions = Permissions.missing
        if missingPermissions.isEmpty { openSetup = false }
    }
}

// MARK: - Setup

/// Shown until all three TCC permissions are granted. macOS requires a human to
/// flip these switches — the app can only ask and link.
struct SetupSheet: View {
    let missing: [Permission]
    let onRefresh: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        SetupContent(
            missing: missing,
            onOpen: { permission in
                Permissions.request(permission)
                Permissions.openSettings(for: permission)
            },
            onCheckAgain: onRefresh,
            onDone: onDismiss)
    }
}
