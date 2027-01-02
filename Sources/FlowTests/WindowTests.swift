import AppKit
import SwiftUI

@testable import FlowKit

/// The main window, and the menus that go with it.
@MainActor
func registerWindowTests(_ suite: TestSuite) async {

    await suite.test("the standard menus exist, so ⌘C ⌘V ⌘A ⌘W ⌘Q work in the window") {
        let menu = MainMenu.build(appName: "Dictate")
        suite.expectEqual(menu.items.compactMap { $0.submenu?.title }.suffix(2), ["Edit", "Window"])
        suite.expectEqual(menu.items.count, 3)
        let expected: [(Int, String, String, String)] = [
            (0, "About Dictate", "", "orderFrontStandardAboutPanel:"), (0, "Hide Dictate", "h", "hide:"), (0, "Quit Dictate", "q", "terminate:"),
            (1, "Undo", "z", "undo:"), (1, "Redo", "Z", "redo:"), (1, "Cut", "x", "cut:"), (1, "Copy", "c", "copy:"),
            (1, "Paste", "v", "paste:"), (1, "Select All", "a", "selectAll:"),
            (2, "Minimize", "m", "performMiniaturize:"), (2, "Close", "w", "performClose:")]
        for (index, title, key, action) in expected {
            let item = menu.items[index].submenu?.items.first { $0.title == title }
            suite.expect(item != nil, "missing \(title)")
            suite.expectEqual(item?.keyEquivalent, key)
            suite.expectEqual(item?.action.map { NSStringFromSelector($0) }, action)
            suite.expect(item?.target == nil, "\(title) must go to whatever has focus")
        }
    }

    // Makes a window, though it never goes on screen.
    guard !skipRendering else { return }

    await suite.test("the window opens dark at 1120 by 700, even on a Mac that saved the old size") {
        suite.expectEqual(DashboardWindowController.autosaveName, "FlowDashboard3")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        DashboardWindowController.configure(window)
        suite.expectEqual(window.contentRect(forFrameRect: window.frame).size, NSSize(width: 1120, height: 700))
        suite.expectEqual(window.contentMinSize, NSSize(width: 780, height: 560))
        suite.expectEqual(window.title, "Dictate")
        suite.expect(window.titleVisibility == .hidden && window.titlebarAppearsTransparent && window.toolbar == nil, "title bar")
        suite.expectEqual(window.appearance?.name, .darkAqua)
        let c = window.backgroundColor.usingColorSpace(.deviceRGB)!
        suite.expectEqual(Int((c.redComponent * 255).rounded()), 0x0D)
    }

    await suite.test("the view in the window leaves its size and its minimum alone") {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true)
        DashboardWindowController.setContent(
            Color.clear.frame(minWidth: 780, minHeight: 560), of: window)
        DashboardWindowController.configure(window)
        settle(window)
        suite.expectEqual(window.frame.size, NSSize(width: 1120, height: 700))
        suite.expectEqual(window.contentMinSize, NSSize(width: 780, height: 560))
    }
}

/// Lays the window out, and gives SwiftUI the turn of the run loop in which it
/// tells the window what sizes its content can be.
@MainActor
private func settle(_ window: NSWindow) {
    window.layoutIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
}
