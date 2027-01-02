import AppKit

/// Copies a past dictation, or pastes it again into the app the person was
/// using. Shared by Home, History and the menu bar.
///
/// Everything it touches is passed in, so the tests never read the real
/// clipboard or permissions, and never send a keystroke.
@MainActor
struct EntryActions {

    enum PasteResult: Equatable {
        case pasted
        /// Accessibility is off, so the text is only on the clipboard. Say so.
        case copiedOnly
        /// The app itself was in front, so there was nothing to paste into.
        /// Nothing is wrong, and no notice is needed.
        case copied
    }

    private let pasteboard: NSPasteboard
    private let isAccessibilityGranted: @MainActor () -> Bool
    private let insert: @MainActor (String) -> TextInserter.Outcome
    private let isFrontmost: @MainActor () -> Bool
    private let hideWindow: @MainActor () -> Void
    private let settle: @MainActor () async -> Void

    init(
        pasteboard: NSPasteboard = .general,
        isAccessibilityGranted: @escaping @MainActor () -> Bool = {
            Permissions.isGranted(.accessibility)
        },
        insert: @escaping @MainActor (String) -> TextInserter.Outcome = {
            TextInserter.insert($0)
        },
        isFrontmost: @escaping @MainActor () -> Bool = { NSApp.isActive },
        hideWindow: @escaping @MainActor () -> Void = {
            NSApp.keyWindow?.orderOut(nil)
            NSApp.hide(nil)
        },
        // Gives focus time to land back on the previous app.
        settle: @escaping @MainActor () async -> Void = {
            try? await Task.sleep(for: .milliseconds(220))
        }
    ) {
        self.pasteboard = pasteboard
        self.isAccessibilityGranted = isAccessibilityGranted
        self.insert = insert
        self.isFrontmost = isFrontmost
        self.hideWindow = hideWindow
        self.settle = settle
    }

    func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// From the window: hides it, then pastes into whatever was behind it.
    func pasteIntoLastApp(_ text: String) async -> PasteResult {
        // Pasting is a synthetic ⌘V, which macOS drops without Accessibility.
        // Hiding the window and then typing nothing looks like a broken
        // button, so stay here and copy instead.
        guard isAccessibilityGranted() else {
            copy(text)
            return .copiedOnly
        }
        hideWindow()
        return await settleAndInsert(text)
    }

    /// From the menu bar: the person's app is already in front, so there is
    /// no window to hide, only a menu to let close.
    func pasteFromMenu(_ text: String) async -> PasteResult {
        guard !isFrontmost() else {
            copy(text)
            return .copied
        }
        guard isAccessibilityGranted() else {
            copy(text)
            return .copiedOnly
        }
        return await settleAndInsert(text)
    }

    private func settleAndInsert(_ text: String) async -> PasteResult {
        await settle()
        switch insert(text) {
        case .pasted: return .pasted
        case .copiedOnly: return .copiedOnly
        }
    }
}
