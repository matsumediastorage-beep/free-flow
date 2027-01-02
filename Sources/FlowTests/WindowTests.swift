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

    await suite.test("the window opens dark at 1120 by 700, in the middle of the screen") {
        // A name of its own, because one that saved the old size would reopen at it.
        suite.expectEqual(DashboardWindowController.autosaveName, "FlowDashboard3")
        withThrowawayName { name in
            let window = makeWindow(name)
            suite.expectEqual(window.contentRect(forFrameRect: window.frame).size, NSSize(width: 1120, height: 700))
            suite.expectEqual(window.contentMinSize, NSSize(width: 780, height: 560))
            suite.expectEqual(window.title, "Dictate")
            suite.expect(window.titleVisibility == .hidden && window.titlebarAppearsTransparent && window.toolbar == nil, "title bar")
            suite.expectEqual(window.appearance?.name, .darkAqua)
            let c = window.backgroundColor.usingColorSpace(.deviceRGB)!
            suite.expectEqual(Int((c.redComponent * 255).rounded()), 0x0D)
            let opened = window.frame
            window.center()
            suite.expectEqual(opened, window.frame, "centred")
        }
    }

    await suite.test("the window reopens at the size and place it was left") {
        withThrowawayName { name in
            let first = makeWindow(name)
            // Clear of the Dock and the menu bar, which macOS moves a window off.
            let screen = NSScreen.screens.first?.visibleFrame ?? .zero
            let left = NSRect(x: screen.minX + 40, y: screen.minY + 20, width: 900, height: 600)
            first.setFrame(left, display: false)
            first.saveFrame(usingName: name)
            first.setFrameAutosaveName("")
            suite.expectEqual(makeWindow(name).frame, left)
            suite.expectEqual(makeWindow(name).frame, left, "opening it must not save another place")
        }
    }

    await suite.test("the view in the window leaves its size and its minimum alone") {
        withThrowawayName { name in
            let window = makeWindow(name)
            settle(window)
            suite.expectEqual(window.frame.size, NSSize(width: 1120, height: 700))
            suite.expectEqual(window.contentMinSize, NSSize(width: 780, height: 560))
        }
    }
}

/// The app's own window, around an empty view with the real one's minimum.
@MainActor
private func makeWindow(_ autosaveName: String) -> NSWindow {
    DashboardWindowController.makeWindow(
        Color.clear.frame(minWidth: 780, minHeight: 560), autosaveName: autosaveName)
}

/// Hands over a name to save a window's frame under, and afterwards removes
/// whatever was saved.
@MainActor
private func withThrowawayName(_ body: (String) -> Void) {
    let name = "FlowTests.\(UUID())"
    body(name)
    for window in NSApplication.shared.windows where window.frameAutosaveName == name {
        window.setFrameAutosaveName("")
    }
    NSWindow.removeFrame(usingName: name)
}

/// Lays the window out, and gives SwiftUI the turn of the run loop in which it
/// tells the window what sizes its content can be.
@MainActor
private func settle(_ window: NSWindow) {
    window.layoutIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
}
