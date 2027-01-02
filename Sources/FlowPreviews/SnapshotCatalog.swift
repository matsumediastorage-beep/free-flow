import AppKit
import SwiftUI

/// One screen, in one state, to draw as a picture.
struct Snapshot {
    let name: String
    /// In points; the picture is twice this in pixels.
    let size: CGSize
    let view: AnyView
}

/// Every picture there is. The tests check each one and `FlowSnapshots` writes
/// them out.
@MainActor
enum SnapshotCatalog {
    /// `icon` is the app icon, for the screens that show the logo.
    static func all(icon: NSImage?) -> [Snapshot] {
        []
    }
}
