import SwiftUI

/// Feeds the History screen from the live history, and does what its buttons ask.
struct HistoryListView: View {
    private let history: HistoryStore
    private let actions: EntryActions

    @State private var search = ""
    @State private var copiedID: UUID?
    /// Clears the mark after a while. A newer one replaces it.
    @State private var copiedTimer: Task<Void, Never>?

    init(history: HistoryStore, actions: EntryActions) {
        self.history = history
        self.actions = actions
    }

    var body: some View {
        HistoryContent(
            isEmpty: history.entries.isEmpty,
            groups: HistoryGrouping.groups(entries: history.entries, query: search, now: Date()),
            query: $search,
            copiedID: copiedID,
            onCopy: copy,
            onPaste: paste,
            onTogglePin: { history.togglePin($0) },
            onDelete: { history.delete($0) }
        )
    }

    private func copy(_ entry: DictationEntry) {
        actions.copy(entry.finalText)
        markCopied(entry)
    }

    private func paste(_ entry: DictationEntry) {
        Task {
            if await actions.pasteIntoLastApp(entry.finalText) == .copiedOnly { markCopied(entry) }
        }
    }

    private func markCopied(_ entry: DictationEntry) {
        copiedID = entry.id
        copiedTimer?.cancel()
        copiedTimer = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled { copiedID = nil }
        }
    }
}
