import Foundation

/// The words for the wait before the speech model is ready, in one place so
/// the pill, the sidebar and the menu say the same thing.
///
/// The long wait is real. The first time a new build opens, loading the model
/// took about two and a half minutes in testing on Apple silicon; every launch
/// after it took seconds. Quitting part-way meant the next launch waited all
/// over again. Someone who has just installed or updated has no way to know
/// any of that, so the app has to say it: what is happening, that it ends, and
/// not to quit.
enum SetupCopy {
    static let reason = "The first launch of a new version takes a few minutes."
    static let keepOpen = "Keep \(AppInfo.name) open."

    /// On the pill, for as long as a long load runs.
    static let pill = "Getting ready. \(reason) \(keepOpen)"

    /// In the menu bar's menu, whose lines have to stay short.
    static let menu = ["A new version takes a few minutes, once.", keepOpen]

    /// The answer to a hold that came before the model was ready.
    ///
    /// Early in a load nobody can tell whether it is the one that takes
    /// seconds or the one that takes minutes, so the short answer promises
    /// neither. It says where the end of the wait will show instead.
    static func stillGettingReady(long: Bool) -> String {
        long ? "Still getting ready. \(reason)" : "Still getting ready. It will say Ready here."
    }

    /// The end of a wait someone was told about.
    static func ready(hotkeyName: String) -> String {
        "Ready. Hold \(hotkeyName) to talk."
    }
}
