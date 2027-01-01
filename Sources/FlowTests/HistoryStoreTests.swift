import Foundation

@testable import FlowKit

@MainActor
func registerHistoryTests(_ suite: TestSuite) async {

    /// A fresh folder per test, so nothing here touches the real history.
    func makeFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("flow-history-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func entry(_ text: String) -> DictationEntry {
        DictationEntry(rawText: text, finalText: text, audioDuration: 1, appName: nil)
    }

    await suite.test("saving on quit has written the file by the time it returns") {
        let folder = makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("history.json")

        let store = HistoryStore(fileURL: file)
        store.add(entry("the last thing said before quitting"))
        // What applicationWillTerminate calls. The process exits right after,
        // so a write that is still in flight at this point never lands.
        store.save()

        let reloaded = HistoryStore(fileURL: file)
        suite.expectEqual(reloaded.entries.count, 1, "the entry never reached disk")
    }

    await suite.test("a history file that is there but can't be opened is kept, never overwritten") {
        let folder = makeFolder()
        let fm = FileManager.default
        defer { try? fm.removeItem(at: folder) }
        let file = folder.appendingPathComponent("history.json")
        let original = Data(#"[{"text": "everything dictated so far"}]"#.utf8)
        try original.write(to: file)
        // No permission to read it: what a file restored from a backup, or
        // copied over from another account, can look like to the app.
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)

        let store = HistoryStore(fileURL: file)
        store.add(entry("the first dictation after the failed read"))
        store.save()

        // Unlock whatever is in the folder now and look for the original.
        var survivors = 0
        for name in try fm.contentsOfDirectory(atPath: folder.path) {
            let url = folder.appendingPathComponent(name)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            if (try? Data(contentsOf: url)) == original { survivors += 1 }
        }
        suite.expectEqual(survivors, 1, "the history that couldn't be opened was replaced")
    }

    await suite.test("a history file that can't be read is set aside, never overwritten") {
        let folder = makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fm = FileManager.default
        let file = folder.appendingPathComponent("history.json")
        // Valid JSON in a shape this version can't decode, which is what an
        // older or newer build's history looks like after a format change.
        let unreadable = Data(#"[{"text": "everything dictated so far"}]"#.utf8)
        try unreadable.write(to: file)

        let store = HistoryStore(fileURL: file)
        suite.expectEqual(store.entries.count, 0)
        store.add(entry("the first dictation after the bad load"))
        store.save()

        let kept = try fm.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("history-unreadable-") }
        suite.expectEqual(kept.count, 1, "the unreadable history was not kept")
        if let name = kept.first {
            let copy = try Data(contentsOf: folder.appendingPathComponent(name))
            suite.expect(copy == unreadable, "the kept copy is not the original file")
        }
        let reloaded = HistoryStore(fileURL: file)
        suite.expectEqual(reloaded.entries.count, 1, "new dictations stopped saving")
    }

    await suite.test("half-written copies from an interrupted save are cleared, and nothing else") {
        let folder = makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fm = FileManager.default
        let file = folder.appendingPathComponent("history.json")
        try Data("[]".utf8).write(to: file)

        // Foundation's atomic write goes to a hidden ".dat.nosync…" sibling and
        // renames it into place; dying in between strands the sibling.
        let abandoned = folder.appendingPathComponent(".dat.nosync161E2.TqZWOk")
        let inFlight = folder.appendingPathComponent(".dat.nosync78C2.v5lIzS")
        let unrelated = folder.appendingPathComponent("notes.txt")
        for url in [abandoned, inFlight, unrelated] {
            try Data("x".utf8).write(to: url)
        }
        let longAgo = Date().addingTimeInterval(-2 * 3600)
        for url in [abandoned, unrelated] {
            try fm.setAttributes([.modificationDate: longAgo], ofItemAtPath: url.path)
        }

        HistoryStore.removeAbandonedSaves(in: folder)

        suite.expect(!fm.fileExists(atPath: abandoned.path), "the abandoned copy is still there")
        suite.expect(fm.fileExists(atPath: inFlight.path), "removed a copy that may still be mid-write")
        suite.expect(fm.fileExists(atPath: unrelated.path), "removed a file that isn't ours")
        suite.expect(fm.fileExists(atPath: file.path), "removed the history itself")
    }
}
