import Foundation
@testable import FlowKit

@MainActor
private final class SlowRecorder: AudioRecording {
    var onLevel: (@Sendable (Float) -> Void)?
    var starts = 0
    var finishes = 0
    var cancels = 0
    var pending: [CheckedContinuation<Void, Error>] = []
    func prewarm() async throws {}
    func beginCapture() async throws {
        starts += 1
        try await withCheckedThrowingContinuation { pending.append($0) }
    }
    func completeStart(failing: Bool = false) {
        let continuation = pending.removeFirst()
        if failing { continuation.resume(throwing: AudioError.noInputDevice) }
        else { continuation.resume() }
    }
    func finish() async -> [Float] {
        finishes += 1
        return [Float](repeating: 0, count: 8000)
    }
    func cancel() { cancels += 1 }
}

private actor TestEngine: TranscriptionEngine {
    var isReady = false
    var loadSeconds: Double = 0
    var warmupSeconds: Double = 0
    var preparing = false
    var pending: CheckedContinuation<Void, Never>?
    var progress: (@Sendable (PreparePhase) -> Void)?
    var transcriptions = 0
    /// Every call to `transcribe`, including ones made before the model loaded.
    var transcribeCalls = 0
    var loadAttempts = 0
    private var loadsToFail = 0
    struct LoadFailure: Error {}
    /// Makes the next `count` loads throw, as a missing model or dead network would.
    func failLoads(_ count: Int) { loadsToFail = count }
    func prepare(progress: @escaping @Sendable (PreparePhase) -> Void) async throws {
        self.progress = progress
        loadAttempts += 1
        if loadsToFail > 0 {
            loadsToFail -= 1
            throw LoadFailure()
        }
        preparing = true
        await withCheckedContinuation { pending = $0 }
        isReady = true
    }
    func finishLoading() { pending?.resume(); pending = nil }
    func reportProgress() { progress?(.warming) }
    func setReady() { isReady = true }
    func transcribe(_ samples: [Float]) async throws -> Transcript {
        transcribeCalls += 1
        guard isReady else { throw TranscriptionError.notReady }
        transcriptions += 1
        return Transcript(text: "Test speech.", processingTime: 0.01)
    }
}

@MainActor
private func eventually(_ condition: () async -> Bool) async -> Bool {
    for _ in 0..<500 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return false
}

@MainActor
private func makeHistory() -> HistoryStore {
    HistoryStore(fileURL: FileManager.default.temporaryDirectory
        .appendingPathComponent("FlowTests-\(UUID()).json"))
}

@MainActor
private func makeController(
    _ recorder: SlowRecorder, _ engine: TestEngine,
    history: HistoryStore? = nil,
    insertText: @escaping @MainActor (String) -> TextInserter.Outcome = { _ in .pasted }
) -> DictationController {
    let defaults = UserDefaults(suiteName: "FlowTests.\(UUID())")!
    // Sounds off, through the registration domain, which exists in memory
    // only. Setting the property instead writes a preference file, and every
    // test run used to leave one per controller in ~/Library/Preferences.
    defaults.register(defaults: ["playSounds": false])
    let settings = Settings(defaults: defaults)
    precondition(!settings.playSounds, "the tests would play sounds: has the setting's key changed?")
    return DictationController(settings: settings, history: history ?? makeHistory(), engine: engine,
        formatter: PassthroughFormatter(), recorder: recorder, insertText: insertText)
}

@MainActor
func registerDictationTests(_ suite: TestSuite) async {
    await suite.test("slow microphone shows starting immediately and release waits for captured audio") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.setReady()
        let c = makeController(recorder, engine)
        c.handle(.armed)
        c.handle(.startedRecording)
        suite.expectEqual(c.state, .starting)
        suite.expect(await eventually { recorder.starts == 1 })
        c.handle(.stoppedRecording)
        suite.expectEqual(c.state, .transcribing)
        suite.expectEqual(recorder.finishes, 0)
        recorder.completeStart()
        suite.expect(await eventually { c.state == .finished("Test speech.") })
        suite.expectEqual(recorder.finishes, 1)
        c.stop()
    }

    await suite.test("cancelled slow startup cannot resurrect recording or overwrite the next session") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        c.handle(.cancelled)
        suite.expectEqual(c.state, .idle)
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 2 })
        recorder.completeStart()
        try? await Task.sleep(for: .milliseconds(20))
        suite.expectEqual(c.state, .starting)
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        suite.expectEqual(recorder.finishes, 0)
        c.stop()
    }

    await suite.test("model progress and completion preserve an active recording") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expectEqual(c.state, .preparing(.loading(0)))
        suite.expect(await eventually { await engine.preparing })
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        await engine.reportProgress()
        await engine.finishLoading()
        suite.expect(await eventually { await engine.isReady })
        try? await Task.sleep(for: .milliseconds(20))
        suite.expectEqual(c.state, .listening)
        // Even a late queued progress callback must be ignored after readiness.
        await engine.reportProgress()
        try? await Task.sleep(for: .milliseconds(20))
        suite.expectEqual(c.state, .listening)
        c.stop()
    }

    await suite.test("busy transcription ignores extra gestures and resumes after model loading") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { await engine.preparing })
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.handle(.stoppedRecording)
        suite.expect(await eventually { recorder.finishes == 1 })
        c.handle(.armed); c.handle(.startedRecording); c.handle(.cancelled)
        suite.expectEqual(recorder.starts, 1)
        suite.expectEqual(c.state, .transcribing)
        await engine.finishLoading()
        suite.expect(await eventually { c.state == .finished("Test speech.") })
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 2 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        try? await Task.sleep(for: .milliseconds(950))
        suite.expectEqual(c.state, .listening)
        c.stop()
    }

    await suite.test("microphone failure during an early release recovers for the next hold") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.setReady()
        let c = makeController(recorder, engine)
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        c.handle(.stoppedRecording)
        recorder.completeStart(failing: true)
        suite.expect(await eventually { c.state == .failed("No microphone available.") })
        try? await Task.sleep(for: .milliseconds(20))
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 2 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.stop()
    }

    await suite.test("a dictation after a failed model load loads the model again and is transcribed") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.failLoads(1)
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { c.state == .failed("Couldn't load the speech model.") })

        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.handle(.stoppedRecording)

        suite.expect(await eventually { await engine.loadAttempts == 2 }, "the load was never retried")
        // The words are already recorded, so this is still a dictation in
        // progress, not a first-run "downloading" screen.
        suite.expectEqual(c.state, .transcribing)
        suite.expectEqual(await engine.transcribeCalls, 0, "transcribed before the model was loaded")
        await engine.finishLoading()
        suite.expect(await eventually { c.state == .finished("Test speech.") })
        c.stop()
    }

    await suite.test("when the model still can't load, the dictation says so and the next one tries again") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.failLoads(2)
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { await engine.loadAttempts == 1 })
        suite.expect(await eventually { c.state == .failed("Couldn't load the speech model.") })

        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.handle(.stoppedRecording)
        suite.expect(await eventually { await engine.loadAttempts == 2 }, "the load was never retried")
        suite.expect(
            await eventually { c.state == .failed("Couldn't load the speech model.") },
            "ended as \(c.state)")
        suite.expectEqual(await engine.transcribeCalls, 0, "asked an unloaded model to transcribe")

        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 2 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.handle(.stoppedRecording)
        suite.expect(await eventually { await engine.loadAttempts == 3 }, "gave up after one retry")
        await engine.finishLoading()
        suite.expect(await eventually { c.state == .finished("Test speech.") })
        c.stop()
    }

    await suite.test("a dictation that could only be copied says so instead of showing success") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.setReady()
        let history = makeHistory()
        let c = makeController(recorder, engine, history: history, insertText: { _ in .copiedOnly })
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.handle(.stoppedRecording)

        suite.expect(await eventually { history.entries.count == 1 }, "the dictation was not kept")
        if case .failed = c.state {} else {
            suite.expect(false, "showed \(c.state) for text that never reached the app")
        }
        // Long enough to read: the ordinary two-second error would be gone.
        try? await Task.sleep(for: .milliseconds(2600))
        if case .failed = c.state {} else {
            suite.expect(false, "the notice was already gone: \(c.state)")
        }
        // ...and then it goes away by itself.
        var cleared = false
        for _ in 0..<80 where !cleared {
            cleared = c.state == .idle
            if !cleared { try? await Task.sleep(for: .milliseconds(50)) }
        }
        suite.expect(cleared, "the notice never went away: \(c.state)")
        c.stop()
    }

    await suite.test("a notice shows on the pill when idle or loading, and not over a dictation") {
        let c = makeController(SlowRecorder(), TestEngine())
        c.showNotice(DictationController.copiedOnlyMessage)
        suite.expectEqual(
            c.state,
            .failed("Copied. Press ⌘V to paste. Dictate needs Accessibility access to type for you."))

        let loading = makeController(SlowRecorder(), TestEngine())
        loading.prepareEngine()  // the first seconds after launch
        suite.expectEqual(loading.state, .preparing(.loading(0)))
        loading.showNotice("x")
        suite.expectEqual(loading.state, .failed("x"))

        let engine = TestEngine()
        await engine.setReady()
        let busy = makeController(SlowRecorder(), engine)
        busy.handle(.armed); busy.handle(.startedRecording)
        let during = busy.state
        suite.expect(during != .idle, "a dictation is under way")
        busy.showNotice("x")
        suite.expectEqual(busy.state, during)
    }

    await suite.test("when a notice goes, a pill that was loading is loading again") {
        let engine = TestEngine()
        let c = makeController(SlowRecorder(), engine)
        c.prepareEngine()
        suite.expect(await eventually { await engine.preparing })
        c.showNotice("x")
        suite.expectEqual(c.state, .failed("x"))
        await engine.reportProgress()  // kept for afterwards, not shown over the notice
        try? await Task.sleep(for: .milliseconds(20))
        suite.expectEqual(c.state, .failed("x"))
        // The notice stays for five seconds.
        for _ in 0..<160 where c.state == .failed("x") { try? await Task.sleep(for: .milliseconds(50)) }
        suite.expectEqual(c.state, .preparing(.warming))
        c.stop()
        await engine.finishLoading()
    }

    await suite.test("a model load that fails under a notice is still reported") {
        let engine = TestEngine()
        let c = makeController(SlowRecorder(), engine)
        await engine.failLoads(1)
        c.prepareEngine()
        c.showNotice("x")  // before the load has run at all
        suite.expectEqual(c.state, .failed("x"))
        suite.expect(
            await eventually { c.state == .failed("Couldn't load the speech model.") }, "still \(c.state)")
        c.stop()
    }

    await suite.test("a model load that fails does not interrupt a recording") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        await engine.failLoads(1)
        c.prepareEngine()
        suite.expect(await eventually { await engine.loadAttempts == 1 })
        try? await Task.sleep(for: .milliseconds(20))
        suite.expectEqual(c.state, .listening)
        c.stop()
    }

    await suite.test("stop while waiting for model cannot paste or transcribe later") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { await engine.preparing })
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.handle(.stoppedRecording)
        suite.expect(await eventually { recorder.finishes == 1 })
        c.stop()
        await engine.finishLoading()
        suite.expect(await eventually { await engine.isReady })
        try? await Task.sleep(for: .milliseconds(20))
        suite.expectEqual(await engine.transcriptions, 0)
        suite.expectEqual(c.state, .idle)
    }
}
