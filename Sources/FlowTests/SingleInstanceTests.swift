import Foundation

@testable import FlowKit

/// A stand-in for a running copy. No real program is looked up or stopped here.
private final class FakeApp: QuittableApp {
    let processIdentifier: pid_t; let bundleIdentifier: String?
    let quitsWhenAsked: Bool, diesWhenForced: Bool
    var hasExited = false; var log: [String] = []
    init(_ pid: pid_t, _ id: String? = "com.matsumedia.flow", quitsWhenAsked: Bool = true, diesWhenForced: Bool = true) {
        processIdentifier = pid; bundleIdentifier = id; self.quitsWhenAsked = quitsWhenAsked; self.diesWhenForced = diesWhenForced }
    func terminate() -> Bool { log.append("ask"); if quitsWhenAsked { hasExited = true }; return true }
    func forceTerminate() -> Bool { log.append("force"); if diesWhenForced { hasExited = true }; return true }
}

/// Which copies the new one asks to quit, and how long it waits for them.
@MainActor func registerSingleInstanceTests(_ suite: TestSuite) async {
    await suite.test("only the bundled app guards against a second copy") {
        suite.expectEqual(SingleInstance.shouldGuard(ownBundleID: "com.matsumedia.flow"), true)
        suite.expectEqual(SingleInstance.shouldGuard(ownBundleID: nil), false)
        suite.expectEqual(SingleInstance.shouldGuard(ownBundleID: "com.example.other"), false)
    }
    await suite.test("only other copies of this app are picked to quit") {
        let apps = [FakeApp(10), FakeApp(20), FakeApp(30, "com.example.other"), FakeApp(40, nil)]
        suite.expectEqual(SingleInstance.others(among: apps, ownPID: 10).map(\.processIdentifier), [20])
        suite.expectEqual(SingleInstance.others(among: [FakeApp(10)], ownPID: 10).count, 0)
    }
    await suite.test("a copy that quits when asked is not forced, and nothing waits") {
        let old = FakeApp(20); var waits = 0
        let result = SingleInstance.quitOthers(among: [FakeApp(10), old], ownPID: 10, wait: { _ in waits += 1 })
        suite.expectEqual(result.asked, [20]); suite.expectEqual(result.forced, [])
        suite.expectEqual(old.log, ["ask"]); suite.expectEqual(waits, 0)
    }
    await suite.test("a copy that ignores the request is stopped after five seconds") {
        let stuck = FakeApp(20, quitsWhenAsked: false); var waits = 0, longest = 0.0
        let result = SingleInstance.quitOthers(among: [stuck], ownPID: 10, wait: { waits += 1; longest = max(longest, $0) })
        suite.expectEqual(result.forced, [20]); suite.expectEqual(stuck.log, ["ask", "force"])
        suite.expectEqual(waits, 50); suite.expectEqual(longest, 0.1)
    }
    await suite.test("a copy that cannot be stopped does not hold the launch up for ever") {
        let immortal = FakeApp(20, quitsWhenAsked: false, diesWhenForced: false); var waits = 0
        let result = SingleInstance.quitOthers(among: [immortal], ownPID: 10, wait: { _ in waits += 1 })
        suite.expectEqual(result.forced, [20]); suite.expectEqual(waits, 60)
    }
    await suite.test("with no other copy nothing is asked and nothing waits") {
        var waits = 0
        let result = SingleInstance.quitOthers(among: [FakeApp(10), FakeApp(30, "com.example.other")], ownPID: 10, wait: { _ in waits += 1 })
        suite.expect(result.asked.isEmpty && result.forced.isEmpty && waits == 0, "nothing to do")
    }
}
