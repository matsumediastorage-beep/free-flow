import AppKit

/// The menu bar item: the app's only persistent UI when idle.
/// `MenuModel` decides what the menu lists; this builds it and acts on it.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {

    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let dictation: DictationController
    private let history: HistoryStore
    private let actions: EntryActions
    private let onOpenDashboard: () -> Void

    init(
        dictation: DictationController,
        history: HistoryStore,
        actions: EntryActions,
        onOpenDashboard: @escaping () -> Void
    ) {
        self.dictation = dictation
        self.history = history
        self.actions = actions
        self.onOpenDashboard = onOpenDashboard
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        super.init()

        statusItem.menu = menu
        menu.delegate = self
        refresh()

        // Reflect recording state in the menu bar icon.
        let existing = dictation.onStateChange
        dictation.onStateChange = { [weak self] state in
            existing?(state)
            self?.updateIcon(for: state)
        }
    }

    func refresh() {
        updateIcon(for: dictation.state)
        rebuildMenu()
    }

    private func updateIcon(for state: DictationState) {
        guard let button = statusItem.button else { return }

        let symbol: String
        switch state {
        case .listening: symbol = "waveform.circle.fill"
        case .starting, .transcribing, .polishing: symbol = "waveform.circle"
        case .failed: symbol = "exclamationmark.triangle"
        case .preparing: symbol = "waveform"
        case .idle, .finished:
            symbol = Permissions.allGranted ? "waveform" : "exclamationmark.triangle"
        }

        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: AppInfo.name)
        button.image?.isTemplate = true
    }

    private func rebuildMenu() {
        let model = MenuModel(
            missing: Permissions.missing,
            isReady: dictation.isEngineReady,
            hotkeyName: dictation.hotkeyName,
            state: dictation.state,
            handsFree: dictation.isHandsFree,
            entries: history.entries)

        menu.removeAllItems()
        for item in model.items {
            menu.addItem(menuItem(for: item))
        }
    }

    private func menuItem(for item: MenuModel.Item) -> NSMenuItem {
        switch item {
        case .note(let text):
            return disabledItem(text)
        case .grant(let permission):
            let item = actionItem("Grant \(permission.title)…", #selector(grantPermission(_:)))
            item.representedObject = permission.rawValue
            return item
        case .separator:
            return .separator()
        case .copyLast:
            return actionItem("Copy last dictation", #selector(copyLast))
        case .pasteLast:
            return actionItem("Paste last dictation", #selector(pasteLast))
        case .recentHeading:
            return disabledItem("Recent")
        case .recent(let id, let title):
            let item = actionItem(title, #selector(copyRecent(_:)))
            item.representedObject = id
            return item
        case .open:
            return actionItem("Open \(AppInfo.name)", #selector(openDashboard), key: "d")
        case .quit:
            // No target: the application itself answers this one.
            return NSMenuItem(
                title: "Quit \(AppInfo.name)",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q")
        }
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func actionItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func grantPermission(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
            let permission = Permission(rawValue: raw)
        else { return }
        Permissions.request(permission)
        Permissions.openSettings(for: permission)
    }

    @objc private func copyLast() {
        guard let entry = latestEntry else { return }
        actions.copy(entry.finalText)
    }

    @objc private func pasteLast() {
        guard let entry = latestEntry else { return }
        Task {
            if await actions.pasteFromMenu(entry.finalText) == .copiedOnly {
                dictation.showNotice(DictationController.copiedOnlyMessage)
            }
        }
    }

    /// The history can change while the menu is open, so the dictation is
    /// looked up when it is chosen, and nothing happens if it has gone.
    @objc private func copyRecent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
            let entry = history.entries.first(where: { $0.id == id })
        else { return }
        actions.copy(entry.finalText)
    }

    private var latestEntry: DictationEntry? {
        HomeModel(entries: history.entries, now: Date()).latest
    }

    @objc private func openDashboard() {
        onOpenDashboard()
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }
}
