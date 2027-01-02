import Foundation

struct Transcript: Sendable {
    let text: String
    /// Time spent in the model, for the log line. The dictation's *audio*
    /// length is computed from the sample count in `DictationController`,
    /// which is the number that reaches history.
    let processingTime: TimeInterval
}

/// What `prepare` is currently doing.
///
/// Worth distinguishing, because the phases fail and feel completely
/// differently. Downloading has a real percentage and only happens once;
/// everything else has no measurable progress, happens on every launch, and
/// used to leave the UI pinned at a percentage looking hung.
enum PreparePhase: Equatable, Sendable {
    /// Fetching weights on first run. 0...1. An engine reports this only while
    /// something is being downloaded.
    case loading(Double)
    /// Everything with no percentage: opening the weights that are on disk,
    /// compiling them, and the throwaway inference that makes CoreML
    /// specialise the graph for the Neural Engine. Seconds, normally.
    case warming
    /// The same work, once it has gone on long enough that it is the long
    /// load: the first launch of a new build, which takes minutes. Never
    /// reported by an engine. `DictationController` shows it in place of
    /// `warming` once a load has run past its `slowSetupDelay`.
    case takingLong
}

/// The speech-to-text backend, behind a protocol so the engine can be swapped
/// (or faked in tests) without touching the rest of the app.
protocol TranscriptionEngine: Actor {

    /// True once models are loaded and `transcribe` will succeed.
    var isReady: Bool { get }

    /// Time spent loading models, and warming them up, on the last `prepare()`.
    var loadSeconds: Double { get }
    var warmupSeconds: Double { get }

    /// Downloads (first run only), loads, and warms the models.
    func prepare(progress: @escaping @Sendable (PreparePhase) -> Void) async throws

    func transcribe(_ samples: [Float]) async throws -> Transcript
}

enum TranscriptionError: LocalizedError {
    case notReady
    case tooShort

    var errorDescription: String? {
        switch self {
        case .notReady: return "The speech model is still loading."
        case .tooShort: return "That was too short to transcribe."
        }
    }
}
