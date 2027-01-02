import Foundation
import ServiceManagement

@testable import FlowKit

/// A stand-in for the login item. The real one is never built or changed here.
private final class FakeLoginItem: LoginItem {
    var isEnabled: Bool; var registerFails = false; var unregisterFails = false; var log: [String] = []
    init(enabled: Bool) { isEnabled = enabled }
    func register() throws { log.append("register"); if registerFails { throw CocoaError(.featureUnsupported) }; isEnabled = true }
    func unregister() throws { log.append("unregister"); if unregisterFails { throw CocoaError(.featureUnsupported) }; isEnabled = false }
}

/// Who sees the note about the new name, and what it does to the login item.
@MainActor func registerRenameNoteTests(_ suite: TestSuite) async {
    func make(stored: String?, data: Bool, item: FakeLoginItem) -> (RenameNoteModel, () -> String?) {
        var saved = stored
        return (RenameNoteModel(stored: stored, hadDataAtLaunch: data, loginItem: item, store: { saved = $0 }), { saved })
    }
    await suite.test("a Mac new to the app never sees the note") {
        let item = FakeLoginItem(enabled: false); let (model, saved) = make(stored: nil, data: false, item: item)
        suite.expect(model.note == nil && !model.opensWindowAtLaunch, "no note"); suite.expectEqual(saved(), "done"); suite.expectEqual(item.log, [])
    }
    await suite.test("an upgraded Mac sees it, and an enabled login item is pointed at the new file") {
        let item = FakeLoginItem(enabled: true); let (model, saved) = make(stored: nil, data: true, item: item)
        suite.expectEqual(model.note, RenameNote(offersLaunchAtLogin: false)); suite.expectEqual(model.opensWindowAtLaunch, true)
        suite.expectEqual(item.log, ["unregister", "register"]); suite.expectEqual(saved(), "pending")
    }
    await suite.test("with launch at login off, the note offers to turn it on") {
        let item = FakeLoginItem(enabled: false); let (model, _) = make(stored: nil, data: true, item: item)
        suite.expectEqual(model.note, RenameNote(offersLaunchAtLogin: true)); suite.expectEqual(item.log, [])
        model.turnOnLaunchAtLogin()
        suite.expectEqual(item.log, ["register"]); suite.expectEqual(model.note, RenameNote(offersLaunchAtLogin: false))
    }
    await suite.test("if re-registering fails, the note offers the button instead") {
        let item = FakeLoginItem(enabled: true); item.registerFails = true
        let (model, _) = make(stored: nil, data: true, item: item)
        suite.expectEqual(model.note, RenameNote(offersLaunchAtLogin: true))
    }
    await suite.test("the note stays until dismissed, without touching the login item or opening the window again") {
        let item = FakeLoginItem(enabled: true); let (model, saved) = make(stored: "pending", data: true, item: item)
        suite.expectEqual(model.note, RenameNote(offersLaunchAtLogin: false)); suite.expectEqual(item.log, [])
        suite.expectEqual(model.opensWindowAtLaunch, false)
        model.dismiss()
        suite.expect(model.note == nil, "gone"); suite.expectEqual(saved(), "done")
    }
    await suite.test("once dismissed it never shows again") {
        let (model, _) = make(stored: "done", data: true, item: FakeLoginItem(enabled: false))
        suite.expect(model.note == nil && !model.opensWindowAtLaunch, "no note")
    }
    /// A model that lists which login item steps it reported as failed.
    func makeReporting(_ item: FakeLoginItem) -> (RenameNoteModel, () -> [String]) {
        var failed: [String] = []
        let model = RenameNoteModel(
            stored: nil, hadDataAtLaunch: true, loginItem: item, store: { _ in },
            onLoginItemError: { step, _ in failed.append(step) })
        return (model, { failed })
    }
    await suite.test("a failed unregister is reported, and registering is still tried") {
        let item = FakeLoginItem(enabled: true); item.unregisterFails = true
        let (model, failed) = makeReporting(item)
        suite.expectEqual(failed(), ["unregister"]); suite.expectEqual(item.log, ["unregister", "register"])
        suite.expectEqual(model.note, RenameNote(offersLaunchAtLogin: false))
    }
    await suite.test("a failed register is reported, at launch and from the note's button") {
        let item = FakeLoginItem(enabled: true); item.registerFails = true
        let (model, failed) = makeReporting(item)
        suite.expectEqual(failed(), ["register"])
        model.turnOnLaunchAtLogin()
        suite.expectEqual(failed(), ["register", "register"])
        suite.expectEqual(model.note, RenameNote(offersLaunchAtLogin: true))
    }
    await suite.test("nothing is reported when the login item does as it is told") {
        let (_, failedAtLaunch) = makeReporting(FakeLoginItem(enabled: true))
        suite.expectEqual(failedAtLaunch(), [])
        let (model, failed) = makeReporting(FakeLoginItem(enabled: false))
        model.turnOnLaunchAtLogin()
        suite.expectEqual(failed(), [])
    }
    await suite.test("the stored note state is read back at the next launch") {
        let defaults = UserDefaults(suiteName: "FlowTests.\(UUID())")!
        suite.expectEqual(Settings(defaults: defaults).renameNote, nil)
        defaults.register(defaults: ["renameNote": "pending"])
        suite.expectEqual(Settings(defaults: defaults).renameNote, "pending")
    }
    await suite.test("the note says what changed") {
        suite.expectEqual(RenameNote.text, "Flow is now Dictate. Your history, words and settings came with you. If Flow was in your Dock, drag Dictate there instead.")
    }
    await suite.test("a Mac counts as upgraded when any of the app's files is already there") {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FlowTests.\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        suite.expectEqual(RenameNote.hadData(in: folder), false)                      // no folder at all
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        suite.expectEqual(RenameNote.hadData(in: folder), false)
        for name in ["history.json", "status.json", "cleanup-status.json"] {
            let file = folder.appendingPathComponent(name)
            try Data("{}".utf8).write(to: file)
            suite.expectEqual(RenameNote.hadData(in: folder), true)
            try FileManager.default.removeItem(at: file)
        }
    }
    await suite.test("status.json reports the login item in plain words") {
        suite.expectEqual(SystemLoginItem.text(for: .enabled), "enabled")
        suite.expectEqual(SystemLoginItem.text(for: .notRegistered), "notRegistered")
        suite.expectEqual(SystemLoginItem.text(for: .requiresApproval), "requiresApproval")
        suite.expectEqual(SystemLoginItem.text(for: .notFound), "notFound")
    }
}
