import SwiftUI

/// Feeds the Home screen from the live history, and does what its buttons ask.
struct HomeView: View {
    private let history: HistoryStore
    private let dictation: DictationController
    private let actions: EntryActions
    private let renameNote: RenameNoteModel
    private let onOpenHistory: () -> Void

    @State private var copiedID: UUID?
    @State private var notice: String?
    /// Each clears its mark after a while. A newer one replaces it.
    @State private var copiedTimer: Task<Void, Never>?
    @State private var noticeTimer: Task<Void, Never>?

    init(
        history: HistoryStore, dictation: DictationController, actions: EntryActions,
        renameNote: RenameNoteModel, onOpenHistory: @escaping () -> Void
    ) {
        self.history = history
        self.dictation = dictation
        self.actions = actions
        self.renameNote = renameNote
        self.onOpenHistory = onOpenHistory
    }

    var body: some View {
        let entries = history.entries
        // Redrawn every minute, so "2 minutes ago" doesn't go stale.
        TimelineView(.everyMinute) { _ in
            HomeContent(
                // The timeline's own date is the start of the minute, which is
                // before a dictation made since then.
                model: HomeModel(entries: entries, now: Date()),
                hotkeyName: dictation.hotkeyName,
                copiedID: copiedID,
                notice: notice,
                onCopy: copy,
                onPasteAgain: pasteAgain,
                onOpenHistory: onOpenHistory,
                note: renameNote.note,
                onDismissNote: renameNote.dismiss,
                onTurnOnLaunchAtLogin: renameNote.turnOnLaunchAtLogin
            )
        }
    }

    private func copy(_ entry: DictationEntry) {
        actions.copy(entry.finalText)
        copiedID = entry.id
        copiedTimer?.cancel()
        copiedTimer = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled { copiedID = nil }
        }
    }

    private func pasteAgain(_ entry: DictationEntry) {
        Task {
            guard await actions.pasteIntoLastApp(entry.finalText) == .copiedOnly else { return }
            notice = DictationController.copiedOnlyMessage
            noticeTimer?.cancel()
            noticeTimer = Task {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { notice = nil }
            }
        }
    }
}
