import Foundation
import Observation
import ServiceManagement
import os

/// What the note needs from the login item. Tests use a stand-in, so they never
/// touch the real one.
protocol LoginItem {
    var isEnabled: Bool { get }
    func register() throws
    func unregister() throws
}

/// This app's own login item. Only `AppDelegate` makes one: registering from a
/// program that isn't the app would add a stray login item to the Mac.
struct SystemLoginItem: LoginItem {
    var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    /// What macOS reports, for `status.json`.
    var statusText: String { Self.text(for: SMAppService.mainApp.status) }

    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }

    static func text(for status: SMAppService.Status) -> String {
        switch status {
        case .enabled: "enabled"
        case .notRegistered: "notRegistered"
        case .requiresApproval: "requiresApproval"
        case .notFound: "notFound"
        @unknown default: "unknown"
        }
    }
}

/// The one-time note about the app's new name.
struct RenameNote: Equatable {
    static let text =
        "Flow is now \(AppInfo.name). Your history, words and settings came with you. If Flow was in your Dock, drag \(AppInfo.name) there instead."

    var offersLaunchAtLogin: Bool

    /// Whether the app has run on this Mac before: true when `history.json`,
    /// `status.json` or `cleanup-status.json` exists in the folder.
    static func hadData(in folder: URL) -> Bool {
        ["history.json", "status.json", "cleanup-status.json"].contains {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }
}

/// Decides whether Home shows the note. It stays until dismissed, across
/// restarts, and a Mac that is new to the app never sees it.
@MainActor
@Observable
final class RenameNoteModel {
    private static let pending = "pending"
    private static let done = "done"
    private nonisolated static let logger = Logger(subsystem: "com.matsumedia.flow", category: "login-item")

    private(set) var note: RenameNote?
    /// True only on the launch that first shows the note.
    let opensWindowAtLaunch: Bool

    private let loginItem: any LoginItem
    private let store: (String) -> Void
    private let onLoginItemError: (_ step: String, _ error: any Error) -> Void

    /// `stored` is nil on the first launch under the new name, then "pending"
    /// or "done". `store` saves the next value. `onLoginItemError` is told which
    /// step failed, "unregister" or "register", and why; it logs unless given.
    init(
        stored: String?, hadDataAtLaunch: Bool, loginItem: any LoginItem,
        store: @escaping (String) -> Void,
        onLoginItemError: @escaping (_ step: String, _ error: any Error) -> Void = logLoginItemError
    ) {
        self.loginItem = loginItem
        self.store = store
        self.onLoginItemError = onLoginItemError
        let isFirstLaunch = stored == nil
        opensWindowAtLaunch = isFirstLaunch && hadDataAtLaunch

        if isFirstLaunch {
            // Saved before the login item is touched, so that happens only once.
            store(hadDataAtLaunch ? Self.pending : Self.done)
            if hadDataAtLaunch, loginItem.isEnabled {
                // It still points at the old file. The launch carries on if this
                // fails. An item left off is offered in the note; one that could
                // not be unregistered may still point at the old file, and only
                // the log says so.
                unregister()
                register()
            }
        }
        if opensWindowAtLaunch || stored == Self.pending {
            note = RenameNote(offersLaunchAtLogin: !loginItem.isEnabled)
        }
    }

    func dismiss() {
        store(Self.done)
        note = nil
    }

    /// The button goes away if this worked.
    func turnOnLaunchAtLogin() {
        register()
        note?.offersLaunchAtLogin = !loginItem.isEnabled
    }

    private func unregister() {
        do { try loginItem.unregister() } catch { onLoginItemError("unregister", error) }
    }

    private func register() {
        do { try loginItem.register() } catch { onLoginItemError("register", error) }
    }

    /// The domain and code are public, so the log can be read afterwards. The
    /// description could name a file, so it stays private.
    private nonisolated static func logLoginItemError(step: String, error: any Error) {
        let details = error as NSError
        logger.error(
            "Login item \(step, privacy: .public) failed: \(details.domain, privacy: .public) \(details.code, privacy: .public) \(details.localizedDescription, privacy: .private)"
        )
    }
}
