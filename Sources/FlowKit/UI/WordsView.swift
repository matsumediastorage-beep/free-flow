import SwiftUI

/// Feeds the Words screen from the saved settings, and keeps the list in them.
struct WordsView: View {
    private let settings: Settings
    private let onOpenSettings: () -> Void

    @State private var draft = ""
    /// Kept rather than worked out while drawing: finding out what cleanup will
    /// do reads the Keychain, which is too slow to repeat on every key press.
    @State private var notice: String?

    init(settings: Settings, onOpenSettings: @escaping () -> Void) {
        self.settings = settings
        self.onOpenSettings = onOpenSettings
    }

    var body: some View {
        WordsContent(
            words: settings.vocabulary,
            draft: $draft,
            notice: notice,
            onAdd: add,
            onRemove: { word in settings.vocabulary.removeAll { $0 == word } },
            onOpenSettings: onOpenSettings
        )
        .onChange(of: settings.cleanupEngine, initial: true) { updateNotice() }
        // Apple Intelligence may have been switched on or off in the meantime.
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            updateNotice()
        }
    }

    private func add() {
        settings.vocabulary = WordList.adding(draft, to: settings.vocabulary)
        draft = ""
    }

    private func updateNotice() {
        notice = WordsNotice.text(for: EffectiveCleanup.resolve(settings.cleanupEngine))
    }
}
