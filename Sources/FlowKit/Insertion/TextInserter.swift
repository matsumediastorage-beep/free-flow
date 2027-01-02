import AppKit
import CoreGraphics

/// Puts text into whatever app currently has focus.
///
/// Method: stash the user's clipboard, put our text on it, synthesize ⌘V, then
/// restore. This is the only approach that works universally — the Accessibility
/// `AXSelectedText` API silently fails in Electron and browser text fields, and
/// typing the string out as synthetic keystrokes is slow and drops characters.
@MainActor
final class TextInserter {

    /// What became of the text.
    enum Outcome: Equatable, Sendable {
        /// ⌘V was sent to the focused app.
        case pasted
        /// macOS won't let this app send keystrokes, so the text was left on
        /// the clipboard for a manual ⌘V.
        case copiedOnly
    }

    /// The inserter the app uses: the real clipboard and real keystrokes.
    static let shared = TextInserter()

    @discardableResult
    static func insert(_ text: String) -> Outcome { shared.insert(text) }

    private typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]

    private static let vKeyCode: CGKeyCode = 9  // kVK_ANSI_V

    /// How long to leave our text on the pasteboard before we put the user's
    /// original contents back.
    ///
    /// A posted ⌘V is only queued: nothing tells us when the target app gets
    /// to it and reads the pasteboard. Browsers, Electron apps and anything
    /// busy while the transcription finishes regularly take longer than a
    /// quarter second, and at 0.25s the restore won the race — they pasted
    /// the old clipboard instead of the dictation. Too long costs nothing
    /// worse than a manual ⌘V in that moment pasting the dictation again.
    static let defaultRestoreDelay: TimeInterval = 1.5

    private let pasteboard: NSPasteboard
    private let restoreDelay: TimeInterval
    private let canSendKeystrokes: @MainActor () -> Bool
    private let sendPaste: @MainActor () -> Void

    /// The user's real clipboard while a restore is waiting, and the change
    /// count of the text we wrote over it.
    private var pendingRestore: (snapshot: Snapshot, changeCount: Int)?
    private var restoreGeneration = 0

    init(
        pasteboard: NSPasteboard = .general,
        restoreDelay: TimeInterval = TextInserter.defaultRestoreDelay,
        canSendKeystrokes: @escaping @MainActor () -> Bool = {
            Permissions.isGranted(.accessibility)
        },
        sendPaste: @escaping @MainActor () -> Void = TextInserter.postCommandV
    ) {
        self.pasteboard = pasteboard
        self.restoreDelay = restoreDelay
        self.canSendKeystrokes = canSendKeystrokes
        self.sendPaste = sendPaste
    }

    @discardableResult
    func insert(_ text: String) -> Outcome {
        guard !text.isEmpty else { return .pasted }

        // Without Accessibility, macOS drops a synthetic ⌘V without a word.
        // Going through the motions would leave nothing typed and then take
        // the text back off the clipboard. Leave it there to paste by hand.
        guard canSendKeystrokes() else {
            restoreGeneration += 1
            pendingRestore = nil
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            return .copiedOnly
        }

        // A restore still waiting means the pasteboard holds our last
        // dictation, not the user's clipboard — keep the snapshot from then.
        let saved: Snapshot
        if let pending = pendingRestore, pending.changeCount == pasteboard.changeCount {
            saved = pending.snapshot
        } else {
            saved = Self.snapshot(of: pasteboard)
        }

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let changeCount = pasteboard.changeCount
        pendingRestore = (snapshot: saved, changeCount: changeCount)
        restoreGeneration += 1
        let generation = restoreGeneration

        sendPaste()

        let pasteboard = self.pasteboard
        DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) { [self] in
            // A newer insert has taken over the restore.
            guard generation == restoreGeneration else { return }
            pendingRestore = nil
            // Something was copied while we waited; that's the clipboard the
            // user wants now, so leave it alone.
            guard pasteboard.changeCount == changeCount else { return }
            Self.restore(saved, to: pasteboard)
        }
        return .pasted
    }

    // MARK: - Clipboard preservation

    /// Copies every representation of every item, so restoring gives back rich
    /// content (styled text, images, files) and not just a plain string.
    private static func snapshot(of pasteboard: NSPasteboard) -> Snapshot {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.map { item in
            var representations: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    representations[type] = data
                }
            }
            return representations
        }
    }

    private static func restore(_ snapshot: Snapshot, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !snapshot.isEmpty else { return }

        let items = snapshot.map { representations -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in representations {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(items)
    }

    // MARK: - Synthetic ⌘V

    private static func postCommandV() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }

        // Don't let our synthetic events inherit the physically-held modifiers.
        // Without this, a still-held Shift turns ⌘V into ⌘⇧V ("paste and match
        // style", or worse depending on the app).
        source.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)

        // Assigning flags explicitly overrides the real keyboard state.
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
