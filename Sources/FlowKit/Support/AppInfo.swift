import Foundation

/// What the app calls itself. Anything on screen that shows the name reads it
/// from here, so it is spelled in one place.
enum AppInfo {
    static let name = "Dictate"

    /// The release number, or "" when there is no app bundle to read it from
    /// (the test program, for one).
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
