import Foundation
import Observation
import os

/// The dictation history, persisted as JSON.
///
/// JSON rather than a database on purpose: even a few thousand dictations is
/// well under a megabyte, and it keeps the app dependency-free. `load`/`save`
/// are the only places that touch disk, so swapping in SQLite later would be a
/// contained change.
@MainActor
@Observable
final class HistoryStore {

    private(set) var entries: [DictationEntry] = []

    private let fileURL: URL
    private let logger = Logger(subsystem: "com.matsumedia.flow", category: "history")
    private var saveTask: Task<Void, Never>?
    /// Set when an unreadable history file couldn't be moved out of the way.
    private var savingDisabled = false

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultURL()
        load()
        // Only in the app's own folder: a caller-supplied path may sit in a
        // directory shared with other things.
        if fileURL == nil {
            Self.removeAbandonedSaves(in: self.fileURL.deletingLastPathComponent())
        }
    }

    static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("history.json")
    }

    // MARK: - Mutations

    func add(_ entry: DictationEntry) {
        entries.insert(entry, at: 0)
        scheduleSave()
    }

    func delete(_ entry: DictationEntry) {
        entries.removeAll { $0.id == entry.id }
        scheduleSave()
    }

    func togglePin(_ entry: DictationEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].isPinned.toggle()
        scheduleSave()
    }

    /// Clears everything except pinned entries.
    func clearUnpinned() {
        entries.removeAll { !$0.isPinned }
        scheduleSave()
    }

    /// Drops unpinned entries older than `days`. Pass 0 to keep forever.
    func pruneOlderThan(days: Int) {
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        let before = entries.count
        entries.removeAll { !$0.isPinned && $0.createdAt < cutoff }
        if entries.count != before { scheduleSave() }
    }

    // MARK: - Persistence

    /// One write at a time, in the order they were asked for, so an older
    /// snapshot can never land on top of a newer one.
    private static let writer = DispatchQueue(
        label: "com.matsumedia.flow.history", qos: .utility)

    /// Debounced so a burst of dictations doesn't rewrite the file repeatedly.
    private func scheduleSave() {
        guard !savingDisabled else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            let snapshot = self.entries
            let url = self.fileURL
            let logger = self.logger
            Self.writer.async { Self.write(snapshot, to: url, logger: logger) }
        }
    }

    /// Writes now and returns once the file is on disk.
    ///
    /// For quitting. A background write started on the way out never finishes:
    /// the process is gone first, which loses the latest change and strands
    /// the half-written copy beside the file.
    func save() {
        guard !savingDisabled else { return }
        saveTask?.cancel()
        let snapshot = entries
        let url = fileURL
        let logger = self.logger
        Self.writer.sync { Self.write(snapshot, to: url, logger: logger) }
    }

    private nonisolated static func write(
        _ entries: [DictationEntry], to url: URL, logger: Logger
    ) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(entries)
            // Atomic: a crash mid-write can't leave a truncated file.
            try data.write(to: url, options: .atomic)
        } catch {
            logger.error("Failed to save history: \(error.localizedDescription)")
        }
    }

    /// Clears out copies of the history left behind by a write that never
    /// finished.
    ///
    /// An atomic write goes to a hidden ".dat.nosync…" sibling first and is
    /// renamed into place. If the app dies in between, the sibling stays — a
    /// full copy of every dictation, each time. Anything an hour old is not a
    /// write in progress.
    nonisolated static func removeAbandonedSaves(in folder: URL) {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-3600)
        let files =
            (try? fm.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where file.lastPathComponent.hasPrefix(".dat.nosync") {
            let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
            if let modified, modified < cutoff {
                try? fm.removeItem(at: file)
            }
        }
    }

    private func load() {
        // Nothing saved yet: a first launch.
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            // It's there but can't be opened (permissions, a failing disk).
            // Carrying on as if there were no history would let the next
            // save replace it.
            logger.error("Couldn't open history: \(error.localizedDescription)")
            setAsideUnreadableHistory()
            return
        }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = try decoder.decode([DictationEntry].self, from: data)
        } catch {
            logger.error("Failed to load history: \(error.localizedDescription)")
            setAsideUnreadableHistory()
        }
    }

    /// Moves a history file this version can't read out of the way.
    ///
    /// Without this the store starts empty and the next save — the first
    /// dictation, or just quitting — replaces every past dictation with that
    /// empty list. The file may be perfectly good to another version of the
    /// app, so it is kept beside the new one rather than deleted.
    private func setAsideUnreadableHistory() {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HHmmss"
        let kept = fileURL.deletingLastPathComponent()
            .appendingPathComponent("history-unreadable-\(stamp.string(from: Date())).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: kept)
            logger.error("Kept the unreadable history as \(kept.lastPathComponent)")
        } catch {
            // Couldn't move it, so the only safe thing left is to not write.
            savingDisabled = true
            logger.error("Couldn't set the unreadable history aside; saving is off this run")
        }
    }
}
