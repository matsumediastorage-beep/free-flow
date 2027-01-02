import FluidAudio
import Foundation
@testable import FlowKit

@MainActor
private final class SlowRecorder: AudioRecording {
    var onLevel: (@Sendable (Float) -> Void)?
    var starts = 0
    var finishes = 0
    var cancels = 0
    var pending: [CheckedContinuation<Void, Error>] = []
    var prewarms = 0
    func prewarm() async throws { prewarms += 1 }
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
        preparing = false
        if failPending {
            failPending = false
            throw LoadFailure()
        }
        isReady = true
    }
    private var failPending = false
    func finishLoading() { pending?.resume(); pending = nil }
    /// Ends the load that is under way as a failure.
    func failLoading() { failPending = true; pending?.resume(); pending = nil }
    func reportProgress() { progress?(.warming) }
    func report(_ phase: PreparePhase) { progress?(phase) }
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
    slowSetupDelay: Duration = .seconds(15),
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
        formatter: PassthroughFormatter(), recorder: recorder, slowSetupDelay: slowSetupDelay,
        insertText: insertText)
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
        // Nothing in the app starts a load under a recording. If something
        // ever does, the recording must not notice.
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.prepareEngine()
        suite.expectEqual(c.state, .listening)
        suite.expect(await eventually { await engine.preparing })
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

    await suite.test("a busy transcription ignores extra gestures, and the next hold records") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.setReady()
        let c = makeController(recorder, engine)
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        // Let go while the microphone is still opening: busy until it has.
        c.handle(.stoppedRecording)
        suite.expectEqual(c.state, .transcribing)
        c.handle(.armed); c.handle(.startedRecording); c.handle(.cancelled)
        suite.expectEqual(recorder.starts, 1)
        suite.expectEqual(c.state, .transcribing)
        recorder.completeStart()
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

    await suite.test("a hold after a failed load starts the load again, and the hold after that is transcribed") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.failLoads(1)
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { c.state == .failed("Couldn't load the speech model.") })
        suite.expectEqual(c.readiness, .failed)

        c.handle(.armed); c.handle(.startedRecording)
        // Nothing is recorded to sit waiting on a load that may take minutes.
        suite.expectEqual(c.state, .failed("Still getting ready. It will say Ready here."))
        suite.expectEqual(c.readiness, .loading(.warming))
        suite.expect(await eventually { await engine.loadAttempts == 2 }, "the load was never retried")
        suite.expectEqual(recorder.starts, 0)
        await engine.finishLoading()
        suite.expect(
            await eventually { c.state == .finished("Ready. Hold Left Shift to talk.") }, "showed \(c.state)")
        suite.expectEqual(c.readiness, .ready)

        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.handle(.stoppedRecording)
        suite.expect(await eventually { c.state == .finished("Test speech.") })
        c.stop()
    }

    await suite.test("when the model still can't load, a hold says so, and the next hold tries again") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.failLoads(2)
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { await engine.loadAttempts == 1 })
        suite.expect(await eventually { c.state == .failed("Couldn't load the speech model.") })

        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { await engine.loadAttempts == 2 }, "the load was never retried")
        suite.expect(
            await eventually { c.state == .failed("Couldn't load the speech model.") },
            "ended as \(c.state)")
        suite.expectEqual(c.readiness, .failed)

        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { await engine.loadAttempts == 3 }, "gave up after one retry")
        await engine.finishLoading()
        suite.expect(await eventually { c.isEngineReady })
        suite.expectEqual(recorder.starts, 0)
        suite.expectEqual(await engine.transcribeCalls, 0, "asked an unloaded model to transcribe")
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
        suite.expectEqual(loading.state, .preparing(.warming))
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

    await suite.test("a hold while the model is still loading records nothing and says so") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.prepareEngine()
        // Nothing is being downloaded until the engine says so.
        suite.expectEqual(c.state, .preparing(.warming))
        suite.expect(await eventually { await engine.preparing })
        c.handle(.armed); c.handle(.startedRecording)
        suite.expectEqual(c.state, .failed("Still getting ready. It will say Ready here."))
        // Letting go is not the end of a dictation either.
        c.handle(.stoppedRecording)
        suite.expectEqual(c.state, .failed("Still getting ready. It will say Ready here."))
        try? await Task.sleep(for: .milliseconds(200))  // past the microphone's head start
        suite.expectEqual(recorder.prewarms, 0, "opened the microphone for a hold that could not record")
        suite.expectEqual(recorder.starts, 0)
        suite.expectEqual(recorder.finishes, 0)
        suite.expectEqual(await engine.transcribeCalls, 0)
        c.stop()
        await engine.finishLoading()
    }

    await suite.test("the pill answers an early hold with Ready once the model is loaded, then clears") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { await engine.preparing })
        c.handle(.armed); c.handle(.startedRecording)
        await engine.finishLoading()
        suite.expect(
            await eventually { c.state == .finished("Ready. Hold Left Shift to talk.") }, "showed \(c.state)")
        suite.expect(c.isEngineReady)
        // The same hold now records.
        c.handle(.armed); c.handle(.startedRecording)
        suite.expectEqual(c.state, .starting)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.stop()

        // Left alone, the answer goes away by itself.
        let quiet = TestEngine()
        let d = makeController(SlowRecorder(), quiet)
        d.prepareEngine()
        suite.expect(await eventually { await quiet.preparing })
        d.handle(.armed); d.handle(.startedRecording)
        await quiet.finishLoading()
        suite.expect(await eventually { d.state == .finished("Ready. Hold Left Shift to talk.") })
        var cleared = false
        for _ in 0..<100 where !cleared {
            cleared = d.state == .idle
            if !cleared { try? await Task.sleep(for: .milliseconds(50)) }
        }
        suite.expect(cleared, "still showing \(d.state)")
    }

    await suite.test("a load nobody was kept waiting by finishes without a word") {
        let engine = TestEngine()
        let c = makeController(SlowRecorder(), engine, slowSetupDelay: .milliseconds(400))
        suite.expectEqual(c.readiness, .loading(.warming), "before the load is even asked for")
        c.prepareEngine()
        suite.expect(await eventually { await engine.preparing })
        await engine.report(.loading(0.4))
        suite.expect(await eventually { c.readiness == .loading(.loading(0.4)) })
        await engine.finishLoading()
        suite.expect(await eventually { c.isEngineReady })
        suite.expectEqual(c.state, .idle)
        suite.expectEqual(c.readiness, .ready)
        // The long-load timer was for a load that is over.
        try? await Task.sleep(for: .milliseconds(600))
        suite.expectEqual(c.state, .idle)
        suite.expectEqual(c.isSetupSlow, false)
    }

    await suite.test("a load that runs long says why, keeps saying it, and ends with Ready") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine, slowSetupDelay: .milliseconds(60))
        c.prepareEngine()
        suite.expectEqual(c.isSetupSlow, false)
        suite.expect(await eventually { c.state == .preparing(.takingLong) }, "still \(c.state)")
        suite.expect(c.isSetupSlow)
        // The engine moving on to its warm-up does not take the explanation away.
        await engine.reportProgress()
        try? await Task.sleep(for: .milliseconds(20))
        suite.expectEqual(c.state, .preparing(.takingLong))

        c.handle(.armed); c.handle(.startedRecording)
        suite.expectEqual(
            c.state,
            .failed("Still getting ready. The first launch of a new version takes a few minutes."))
        suite.expectEqual(recorder.starts, 0)
        // When that notice goes, the explanation is back. It stays four seconds.
        for _ in 0..<120 where c.state != .preparing(.takingLong) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        suite.expectEqual(c.state, .preparing(.takingLong))

        await engine.finishLoading()
        suite.expect(
            await eventually { c.state == .finished("Ready. Hold Left Shift to talk.") }, "showed \(c.state)")
        suite.expectEqual(c.isSetupSlow, false)
        c.stop()
    }

    await suite.test("a download keeps its percentage however long it takes, and the wait after it is explained") {
        let engine = TestEngine()
        let c = makeController(SlowRecorder(), engine, slowSetupDelay: .milliseconds(60))
        c.prepareEngine()
        suite.expect(await eventually { await engine.preparing })
        await engine.report(.loading(0.4))
        suite.expect(await eventually { c.state == .preparing(.loading(0.4)) })
        try? await Task.sleep(for: .milliseconds(120))  // past the delay
        suite.expectEqual(c.state, .preparing(.loading(0.4)))
        suite.expect(c.isSetupSlow, "a long download is a long setup too")
        // Downloaded. What comes next has no percentage.
        await engine.report(.warming)
        suite.expect(await eventually { c.state == .preparing(.takingLong) }, "showed \(c.state)")
        c.stop()
        await engine.finishLoading()
    }

    await suite.test("a long load that fails is reported as a failure, and is no longer a wait") {
        let engine = TestEngine()
        let c = makeController(SlowRecorder(), engine, slowSetupDelay: .milliseconds(20))
        c.prepareEngine()
        suite.expect(await eventually { c.state == .preparing(.takingLong) }, "still \(c.state)")
        suite.expectEqual(c.readiness, .loading(.takingLong))
        await engine.failLoading()
        suite.expect(
            await eventually { c.state == .failed("Couldn't load the speech model.") }, "still \(c.state)")
        suite.expectEqual(c.isSetupSlow, false, "nothing is loading any more")
        suite.expectEqual(c.readiness, .failed)
        c.stop()
    }

    await suite.test("a retry that runs long is explained like any long load, and is one retry") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.failLoads(1)
        let c = makeController(recorder, engine, slowSetupDelay: .milliseconds(60))
        c.prepareEngine()
        suite.expect(await eventually { c.readiness == .failed })
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { c.readiness == .loading(.takingLong) }, "\(c.readiness)")
        // The notice covers the pill, not the load.
        suite.expectEqual(c.state, .failed("Still getting ready. It will say Ready here."))
        c.handle(.armed); c.handle(.startedRecording)
        suite.expectEqual(
            c.state,
            .failed("Still getting ready. The first launch of a new version takes a few minutes."))
        suite.expectEqual(recorder.starts, 0)
        suite.expectEqual(await engine.loadAttempts, 2, "one retry, not one for each hold")
        c.stop()
        await engine.finishLoading()
    }

    await suite.test("a double tap while the model is loading is turned away too, and leaves hands-free off") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { await engine.preparing })
        // What the key's state machine sends for the second tap.
        c.handle(.handsFreeChanged(true)); c.handle(.armed); c.handle(.startedRecording)
        suite.expectEqual(c.state, .failed("Still getting ready. It will say Ready here."))
        suite.expectEqual(c.isHandsFree, false)
        suite.expectEqual(recorder.starts, 0)
        c.stop()
        await engine.finishLoading()
    }

    await suite.test("a hold that began just before the model was ready records") {
        let recorder = SlowRecorder(), engine = TestEngine()
        let c = makeController(recorder, engine)
        c.prepareEngine()
        suite.expect(await eventually { await engine.preparing })
        c.handle(.armed)
        await engine.finishLoading()
        suite.expect(await eventually { c.isEngineReady })
        c.handle(.startedRecording)
        suite.expectEqual(c.state, .starting)
        suite.expect(await eventually { recorder.starts == 1 })
        recorder.completeStart()
        suite.expect(await eventually { c.state == .listening })
        c.stop()
    }

    await suite.test("only fetching is shown as a download: not compiling, and not files already on disk") {
        func phase(_ fraction: Double, _ phase: DownloadPhase) -> PreparePhase {
            ParakeetEngine.phase(for: DownloadProgress(fractionCompleted: fraction, phase: phase))
        }
        suite.expectEqual(phase(0, .listing), .loading(0))
        suite.expectEqual(phase(0.3, .downloading(completedFiles: 2, totalFiles: 9)), .loading(0.3))
        // The library counts this as the second half of one progress. It has
        // no percentage anyone can use, and on a first install it is minutes.
        suite.expectEqual(phase(0.75, .compiling(modelName: "Encoder")), .warming)
        // What the library sends for a model whose files are already here. It
        // comes once for each model after the first, in between the compiling.
        suite.expectEqual(phase(0.5, .downloading(completedFiles: 0, totalFiles: 0)), .warming)
    }

    await suite.test("stop while a dictation waits for the microphone cannot paste or transcribe later") {
        let recorder = SlowRecorder(), engine = TestEngine()
        await engine.setReady()
        let c = makeController(recorder, engine)
        c.handle(.armed); c.handle(.startedRecording)
        suite.expect(await eventually { recorder.starts == 1 })
        c.handle(.stoppedRecording)
        suite.expectEqual(c.state, .transcribing)
        c.stop()
        recorder.completeStart()
        try? await Task.sleep(for: .milliseconds(40))
        suite.expectEqual(await engine.transcriptions, 0)
        suite.expectEqual(recorder.finishes, 0)
        suite.expectEqual(c.state, .idle)
    }
}
