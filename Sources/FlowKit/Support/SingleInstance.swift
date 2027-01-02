import AppKit

/// What the one-copy guard needs from a running program. Tests use a stand-in,
/// so they never look up or stop a real one.
protocol QuittableApp {
    var processIdentifier: pid_t { get }
    var bundleIdentifier: String? { get }
    var hasExited: Bool { get }
    @discardableResult func terminate() -> Bool
    @discardableResult func forceTerminate() -> Bool
}

extension NSRunningApplication: QuittableApp {
    /// Asks the system whether the process is still there. `isTerminated` only
    /// changes while a run loop is running, and the guard runs before there is one.
    var hasExited: Bool { kill(processIdentifier, 0) == -1 && errno == ESRCH }
}

/// Keeps two copies of the app from running side by side: both would listen for
/// the dictation key and write the same history file.
enum SingleInstance {
    static let bundleID = "com.matsumedia.flow"

    private static let pause: TimeInterval = 0.1
    private static let checksAfterAsking = 50
    private static let checksAfterForcing = 10

    /// Only the bundled app guards: a bare executable (`swift run`, tests, the
    /// picture tool) never quits anything.
    static func shouldGuard(ownBundleID: String?) -> Bool {
        ownBundleID == bundleID
    }

    /// The other running copies: same bundle ID, a different process.
    static func others(among apps: [any QuittableApp], ownPID: pid_t) -> [any QuittableApp] {
        apps.filter { $0.bundleIdentifier == bundleID && $0.processIdentifier != ownPID }
    }

    /// Asks each other copy to quit and gives them five seconds. Force-quits what
    /// is left, then waits up to one more second, so a copy that cannot be
    /// stopped never holds the launch up for ever.
    @discardableResult
    static func quitOthers(
        among apps: [any QuittableApp],
        ownPID: pid_t,
        wait: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) -> (asked: [pid_t], forced: [pid_t]) {
        let copies = others(among: apps, ownPID: ownPID)
        for copy in copies { copy.terminate() }
        waitForExit(of: copies, checks: checksAfterAsking, wait: wait)

        let stuck = copies.filter { !$0.hasExited }
        for copy in stuck { copy.forceTerminate() }
        waitForExit(of: stuck, checks: checksAfterForcing, wait: wait)

        return (copies.map(\.processIdentifier), stuck.map(\.processIdentifier))
    }

    /// Returns as soon as every copy has exited, or after `checks` pauses.
    private static func waitForExit(
        of copies: [any QuittableApp], checks: Int, wait: (TimeInterval) -> Void
    ) {
        for _ in 0..<checks {
            if copies.allSatisfy(\.hasExited) { return }
            wait(pause)
        }
    }
}
