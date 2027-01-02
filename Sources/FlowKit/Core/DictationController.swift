import AppKit
import Foundation
import Observation
import os

enum DictationState: Equatable, Sendable {
    case idle
    /// The speech model is not ready yet: a first-run download, the load from
    /// disk, the warm-up. A hold is turned away until it is over.
    case preparing(PreparePhase)
    case starting
    case listening
    case transcribing
    /// The AI pass is fixing and polishing the transcript.
    case polishing
    case finished(String)
    case failed(String)
}

/// Where the speech model stands, for the screens that say so. Not the
/// pill's state: a notice over the pill leaves this as it was.
enum Readiness: Equatable, Sendable {
    case ready
    /// A load is running, or about to.
    case loading(PreparePhase)
    /// The last load failed and nothing is loading. A hold tries again.
    case failed
}

/// Orchestrates one dictation, start to finish:
/// hotkey → mic → Parakeet → cleanup → paste → history.
@MainActor
@Observable
final class DictationController {

    private(set) var state: DictationState = .idle {
        didSet {
            guard state != oldValue else { return }
            onStateChange?(state)
        }
    }
    /// 0...1 mic level, drives the overlay waveform.
    private(set) var level: Float = 0
    private(set) var isHandsFree = false
    private(set) var isEngineReady = false
    /// True from when a load has run past `slowSetupDelay` until it ends: the
    /// wait is minutes, not seconds, and the UI says so.
    private(set) var isSetupSlow = false

    var readiness: Readiness {
        if isEngineReady { return .ready }
        if let preparePhase { return .loading(preparePhase) }
        return modelLoadFailed ? .failed : .loading(.warming)
    }

    /// Lets the overlay show and hide itself without polling.
    var onStateChange: ((DictationState) -> Void)?

    /// Fired once models are loaded and warmed, with how long each phase took.
    var onEngineReady: ((_ loadSeconds: Double, _ warmupSeconds: Double) -> Void)?

    private let settings: Settings
    private let history: HistoryStore
    private let engine: any TranscriptionEngine
    private let recorder: any AudioRecording
    private let monitor = HotkeyMonitor()
    private let logger = Logger(subsystem: "com.matsumedia.flow", category: "dictation")

    /// Swapped when the user toggles AI cleanup or sets a key.
    var formatter: any TextFormatter

    /// Captured when the trigger is pressed — by paste time it's still the
    /// frontmost app, since our overlay never takes focus.
    private var targetApp: NSRunningApplication?

    /// Debounces opening the mic; see `schedulePrewarm()`.
    private var prewarmTask: Task<Void, Never>?

    /// The model load: running, or finished and kept. Nil before the first
    /// one and after one that failed.
    private var prepareTask: Task<Void, Never>?
    private var preparePhase: PreparePhase?
    /// The last load failed, and no other has started since.
    private var modelLoadFailed = false
    /// How long a load may run before it counts as the long one. An ordinary
    /// launch loads in well under this.
    private let slowSetupDelay: Duration
    private var slowSetupTask: Task<Void, Never>?
    /// A hold was turned away during this load, so its end is worth a word.
    private var keptSomeoneWaiting = false
    private var startTask: Task<Bool, Never>?
    private var processTask: Task<Void, Never>?
    private var feedbackTask: Task<Void, Never>?
    private var session = UUID()
    private var recordingActive = false
    private var processing = false
    private let insertText: @MainActor (String) -> TextInserter.Outcome
    private let readContext: @Sendable () async -> String?

    /// Text before the cursor, read once per dictation as recording starts —
    /// while the target field is certainly still focused.
    private var contextTask: Task<String?, Never>?

    init(
        settings: Settings,
        history: HistoryStore,
        engine: any TranscriptionEngine,
        formatter: any TextFormatter = LocalFormatter(),
        recorder: any AudioRecording = AudioRecorder(),
        slowSetupDelay: Duration = .seconds(15),
        insertText: @escaping @MainActor (String) -> TextInserter.Outcome = {
            TextInserter.insert($0)
        },
        readContext: @escaping @Sendable () async -> String? = { await FocusedTextContext.read() }
    ) {
        self.settings = settings
        self.history = history
        self.engine = engine
        self.formatter = formatter
        self.recorder = recorder
        self.slowSetupDelay = slowSetupDelay
        self.insertText = insertText
        self.readContext = readContext

        recorder.onLevel = { [weak self] value in
            MainActor.assumeIsolated { self?.level = value }
        }
        monitor.onEvent = { [weak self] event in
            self?.handle(event)
        }
    }

    // MARK: - Lifecycle

    /// True once the event tap is live and the hotkey actually works.
    var isListening: Bool { monitor.isRunning }

    /// The trigger key's display name, for UI that shouldn't hardcode it.
    var hotkeyName: String { settings.hotkey.displayName }

    /// Returns false when the event tap was refused, which always means
    /// permissions aren't granted yet.
    @discardableResult
    func start() -> Bool {
        monitor.hotkey = settings.hotkey
        monitor.machine.holdThreshold = settings.holdThreshold
        history.pruneOlderThan(days: settings.retentionDays)
        return monitor.start()
    }

    func stop() {
        monitor.stop()
        session = UUID()
        prewarmTask?.cancel()
        startTask?.cancel()
        processTask?.cancel()
        feedbackTask?.cancel()
        contextTask?.cancel()
        contextTask = nil
        recordingActive = false
        processing = false
        isHandsFree = false
        recorder.cancel()
        state = .idle
    }

    private static let modelLoadFailedMessage = "Couldn't load the speech model."
    static let copiedOnlyMessage =
        "Copied. Press ⌘V to paste. \(AppInfo.name) needs Accessibility access to type for you."

    /// Downloads (first run) and loads the speech models.
    ///
    /// Called at launch, and again by a hold that finds the last load failed.
    func prepareEngine() {
        guard prepareTask == nil else { return }
        modelLoadFailed = false
        // Not `.loading`: nothing is being downloaded until the engine says
        // so, and on every launch but the first nothing ever is.
        preparePhase = .warming
        // Never over a dictation's own state, whenever this is called.
        if !recordingActive, !processing { state = .preparing(.warming) }
        watchForSlowSetup()
        prepareTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.engine.prepare { phase in
                    Task { @MainActor [weak self] in
                        guard let self, self.preparePhase != nil else { return }
                        self.show(phase)
                    }
                }
                let announce = self.isSetupSlow || self.keptSomeoneWaiting
                self.endSetup()
                self.isEngineReady = true
                self.settleAfterLoading(announce: announce)

                let load = await self.engine.loadSeconds
                let warmup = await self.engine.warmupSeconds
                self.logger.info(
                    "Engine ready — load \(load, format: .fixed(precision: 2))s, warmup \(warmup, format: .fixed(precision: 2))s"
                )
                self.onEngineReady?(load, warmup)
            } catch {
                self.logger.error("Model load failed: \(error.localizedDescription)")
                self.endSetup()
                self.prepareTask = nil  // A later attempt may retry.
                self.modelLoadFailed = true
                switch self.state {
                case .preparing:
                    self.reportModelLoadFailure()
                case .failed where !self.recordingActive && !self.processing:
                    // A notice was covering the loading pill.
                    self.reportModelLoadFailure()
                case .idle, .starting, .listening, .transcribing, .polishing, .finished, .failed:
                    // Stopped, or a dictation, whose own state stays. The
                    // sidebar and the menu say the load failed either way.
                    break
                }
            }
        }
    }

    private func reportModelLoadFailure() {
        state = .failed(Self.modelLoadFailedMessage)
        clearFailureSoon()
    }

    /// True while the model is loading, and after a load that failed: nothing
    /// said now could be transcribed for seconds, for minutes, or at all.
    /// False before the first load is asked for, which the app does at launch.
    private var turnsHoldsAway: Bool {
        !isEngineReady && (prepareTask != nil || modelLoadFailed)
    }

    /// Takes a phase from the engine. Once the load has run long, a phase with
    /// no percentage is shown as the long load; a download keeps its own.
    private func show(_ phase: PreparePhase) {
        let shown: PreparePhase = isSetupSlow && phase == .warming ? .takingLong : phase
        preparePhase = shown
        if case .preparing = state { state = .preparing(shown) }
    }

    private func watchForSlowSetup() {
        slowSetupTask?.cancel()
        slowSetupTask = Task { [weak self, slowSetupDelay] in
            try? await Task.sleep(for: slowSetupDelay)
            guard !Task.isCancelled, let self, let phase = self.preparePhase else { return }
            self.isSetupSlow = true
            self.show(phase)
        }
    }

    private func endSetup() {
        slowSetupTask?.cancel()
        slowSetupTask = nil
        preparePhase = nil
        isSetupSlow = false
        keptSomeoneWaiting = false
    }

    /// The pill once a load has worked. Normally nothing. After a long load,
    /// or one a hold was turned away from, the word that the wait is over.
    private func settleAfterLoading(announce: Bool) {
        switch state {
        case .preparing:
            // A key that is down right now is about to get its own state.
            if announce, !recordingActive { showReady() } else { state = .idle }
        case .failed(let text)
        where !recordingActive && !processing
            && [true, false].contains(where: { SetupCopy.stillGettingReady(long: $0) == text }):
            showReady()  // "Still getting ready" has just stopped being true.
        case .idle, .starting, .listening, .transcribing, .polishing, .finished, .failed:
            break  // Stopped, a dictation, or another notice that clears itself.
        }
    }

    private func showReady() {
        state = .finished(SetupCopy.ready(hotkeyName: hotkeyName))
        feedbackTask?.cancel()
        let token = session
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, self.session == token, case .finished = self.state
            else { return }
            self.restoreIdleState()
        }
    }

    /// Ends a hold made before the model is ready, and says why.
    ///
    /// Such a hold used to be recorded and kept until the model was ready.
    /// That suits a load of a second or two. On the first launch of a new
    /// build the pill then sat on "Transcribing" for minutes, which reads as
    /// broken, and would have typed the words into whatever had the focus by
    /// the time it finished.
    private func turnAwayUntilReady() {
        session = UUID()
        recordingActive = false
        prewarmTask?.cancel()
        monitor.machine.reset()
        isHandsFree = false
        recorder.cancel()
        // The last load failed: no network on a first run, or the model's
        // drive wasn't attached. Nothing else tries again, so without this
        // the app stays deaf until it is relaunched.
        if prepareTask == nil { prepareEngine() }
        keptSomeoneWaiting = true
        state = .failed(SetupCopy.stillGettingReady(long: isSetupSlow))
        clearFailureSoon(after: .seconds(4))
    }

    /// Re-reads settings that affect the hotkey.
    func applySettings() {
        monitor.hotkey = settings.hotkey
        monitor.machine.holdThreshold = settings.holdThreshold
    }

    // MARK: - Hotkey events

    func handle(_ event: HotkeyEvent) {
        switch event {
        case .armed:
            // Do not let a second gesture overwrite audio or paste out of order.
            guard !processing else {
                monitor.machine.reset()
                isHandsFree = false
                return
            }
            feedbackTask?.cancel()
            session = UUID()
            recordingActive = true
            targetApp = NSWorkspace.shared.frontmostApplication
            // A hold that will be turned away has no use for the microphone.
            if !turnsHoldsAway { schedulePrewarm() }

        case .startedRecording:
            guard recordingActive, !processing else { return }
            guard !turnsHoldsAway else {
                turnAwayUntilReady()
                return
            }
            prewarmTask?.cancel()
            state = .starting
            beginGatheringContext()
            let token = session
            let startedAt = Date()
            startTask = Task { [weak self] in
                guard let self, !Task.isCancelled else { return false }
                do {
                    try await self.recorder.beginCapture()
                    guard !Task.isCancelled, self.session == token else { return false }
                    self.logger.info("Microphone ready in \(Date().timeIntervalSince(startedAt), format: .fixed(precision: 3))s")
                    self.level = 0
                    // A release can arrive while the audio device is opening.
                    if !self.processing {
                        self.state = .listening
                        self.play(.start)
                    }
                    return true
                } catch {
                    guard !Task.isCancelled, self.session == token else { return false }
                    self.recordingActive = false
                    self.monitor.machine.reset()
                    self.isHandsFree = false
                    self.recorder.cancel()
                    self.state = .failed(error.localizedDescription)
                    self.clearFailureSoon()
                    return false
                }
            }

        case .stoppedRecording:
            guard recordingActive, !processing else { return }
            prewarmTask?.cancel()
            recordingActive = false
            processing = true
            state = .transcribing
            play(.stop)
            process()

        case .cancelled:
            guard recordingActive, !processing else { return }
            session = UUID()
            recordingActive = false
            prewarmTask?.cancel()
            startTask?.cancel()
            contextTask?.cancel()
            contextTask = nil
            recorder.cancel()
            level = 0
            restoreIdleState()

        case .handsFreeChanged(let on):
            isHandsFree = on
        }
    }

    /// Starts the two things that can happen while you talk instead of after:
    /// reading the text around the cursor, and opening the connection the AI
    /// pass will use. Both would otherwise add to the wait after release.
    private func beginGatheringContext() {
        let formatter = self.formatter
        if formatter.usesAI {
            Task.detached(priority: .utility) { await formatter.prepare() }
        }
        if formatter.usesAI, settings.useScreenContext {
            let read = readContext
            contextTask = Task.detached(priority: .userInitiated) { await read() }
        } else {
            contextTask = nil
        }
    }

    private func restoreIdleState() {
        state = preparePhase.map { .preparing($0) } ?? .idle
    }

    // MARK: - Mic pre-warm

    /// Waits a beat before opening the mic.
    ///
    /// The trigger arms on every press, and with Left Shift that means every
    /// capital letter you type. Opening `AVAudioEngine` that often would flicker
    /// macOS's orange mic indicator constantly and churn the audio device for no
    /// reason — a `Shift+A` is over in ~50ms and never becomes a recording.
    ///
    /// Waiting 120ms skips all of those, while still leaving ~180ms of the hold
    /// guard for the engine's ~100ms startup, so the mic is live by the time
    /// recording actually begins.
    private func schedulePrewarm() {
        prewarmTask?.cancel()
        let token = session
        prewarmTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, self.session == token else { return }
            do {
                try await self.recorder.prewarm()
            } catch {
                self.logger.error("Mic prewarm failed: \(error.localizedDescription)")
                // A deliberate hold retries and reports an error if needed.
            }
        }
    }

    // MARK: - The pipeline

    private func process() {
        let appName = targetApp?.localizedName
        let vocabulary = settings.vocabulary
        let formatter = self.formatter
        let style = settings.cleanupStyle
        let token = session
        let startup = startTask
        let pendingContext = contextTask
        contextTask = nil

        processTask = Task { [weak self] in
            guard let self else { return }
            defer { if self.session == token { self.processing = false } }
            guard await startup?.value == true,
                !Task.isCancelled, self.session == token else { return }
            let samples = await self.recorder.finish()
            let duration = Double(samples.count) / AudioRecorder.sampleRate
            guard !Task.isCancelled, self.session == token else { return }
            do {
                // No waiting for a model here: a hold made before it is ready
                // is turned away as it starts, and never gets this far.
                let transcript = try await self.engine.transcribe(samples)
                try Task.checkCancellation()

                guard !transcript.text.isEmpty else {
                    self.state = .idle
                    return
                }

                let preceding = await pendingContext?.value
                try Task.checkCancellation()

                if formatter.usesAI { self.state = .polishing }
                let context = FormattingContext(
                    appName: appName,
                    vocabulary: vocabulary,
                    precedingText: preceding,
                    style: style
                )
                let finalText = await formatter.format(transcript.text, context: context)

                try Task.checkCancellation()
                guard self.session == token else { return }
                // "Hello" then dictating "world" should read "Hello world",
                // not "Helloworld".
                let pasted =
                    FocusedTextContext.needsLeadingSpace(before: preceding, inserting: finalText)
                    ? " " + finalText : finalText
                let outcome = self.insertText(pasted)

                self.history.add(
                    DictationEntry(
                        rawText: transcript.text,
                        finalText: finalText,
                        audioDuration: duration,
                        appName: appName
                    ))

                self.logger.info(
                    "Transcribed \(transcript.text.count) chars in \(transcript.processingTime, format: .fixed(precision: 3))s"
                )

                switch outcome {
                case .pasted:
                    self.state = .finished(finalText)
                    self.feedbackTask = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(900))
                        guard !Task.isCancelled, let self, self.session == token else { return }
                        self.restoreIdleState()
                    }
                case .copiedOnly:
                    // Showing the checkmark here would say the text was typed
                    // when nothing reached the app. It is in History and on
                    // the clipboard, so say where it went and how to fix it,
                    // for long enough to read.
                    self.state = .failed(Self.copiedOnlyMessage)
                    self.clearFailureSoon(after: .seconds(5))
                }

            } catch is CancellationError {
                return
            } catch let error as TranscriptionError {
                // "Too short" is the common accidental-trigger case; not worth
                // shouting about.
                if case .tooShort = error {
                    self.state = .idle
                } else {
                    self.state = .failed(error.localizedDescription)
                    self.clearFailureSoon()
                }
            } catch {
                self.logger.error("Transcription failed: \(error.localizedDescription)")
                self.state = .failed("Transcription failed.")
                self.clearFailureSoon()
            }
        }
    }

    // MARK: - Feedback

    private enum Cue {
        case start, stop

        /// System sounds rather than bundled assets — they're already tuned to
        /// the user's alert volume and feel native.
        var soundName: String {
            switch self {
            case .start: return "Tink"
            case .stop: return "Pop"
            }
        }
    }

    private func play(_ cue: Cue) {
        guard settings.playSounds else { return }
        NSSound(named: cue.soundName)?.play()
    }

    /// Shows a short message on the pill for five seconds, then puts back what
    /// was there. Does nothing during a dictation, whose own state matters more.
    func showNotice(_ message: String) {
        switch state {
        case .idle, .preparing:
            state = .failed(message)
            clearFailureSoon(after: .seconds(5))
        case .starting, .listening, .transcribing, .polishing, .finished, .failed:
            break
        }
    }

    private func clearFailureSoon(after delay: Duration = .seconds(2)) {
        feedbackTask?.cancel()
        let token = session
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.session == token, case .failed = self.state else { return }
            self.restoreIdleState()
        }
    }
}
