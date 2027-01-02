import Foundation

/// The words for the wait before the speech model is ready, in one place so
/// the pill, the sidebar and the menu say the same thing.
///
/// The long wait is real, and rare. In testing on Apple silicon one launch
/// took about two and a half minutes to load the model: the first after the
/// app was installed under a new name. Launches after it took seconds, and so
/// did the first launch of a later build put in the same place. Quitting
/// part-way meant the next launch waited all over again. What sets the long
/// one off was not pinned down, so the words give no reason they cannot keep:
/// they say what is happening, that it can take minutes, and not to quit.
enum SetupCopy {
    static let reason = "This can take a few minutes."
    static let keepOpen = "Keep \(AppInfo.name) open."

    /// On the pill, for as long as a long load runs.
    static let pill = "Getting ready. \(reason) \(keepOpen)"

    /// In the menu bar's menu, whose lines have to stay short.
    static let menu = [reason, keepOpen]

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
