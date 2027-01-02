import AppKit

/// The standard menus. ⌘C, ⌘V, ⌘W and the rest are menu items on a Mac: with no
/// menu to find them in, they do nothing in the window.
@MainActor
enum MainMenu {

    /// No item has a target, so each goes to whatever has focus.
    static func build(appName: String) -> NSMenu {
        let menu = NSMenu()
        add(
            appName,
            [
                item(
                    "About \(appName)",
                    #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
                .separator(),
                item("Hide \(appName)", #selector(NSApplication.hide(_:)), key: "h"),
                .separator(),
                item("Quit \(appName)", #selector(NSApplication.terminate(_:)), key: "q"),
            ], to: menu)
        add(
            "Edit",
            [
                // Nothing in AppKit declares these two where `#selector` can see them.
                item("Undo", Selector(("undo:")), key: "z"),
                // A capital letter means Shift as well.
                item("Redo", Selector(("redo:")), key: "Z"),
                .separator(),
                item("Cut", #selector(NSText.cut(_:)), key: "x"),
                item("Copy", #selector(NSText.copy(_:)), key: "c"),
                item("Paste", #selector(NSText.paste(_:)), key: "v"),
                item("Select All", #selector(NSText.selectAll(_:)), key: "a"),
            ], to: menu)
        add(
            "Window",
            [
                item("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"),
                item("Close", #selector(NSWindow.performClose(_:)), key: "w"),
            ], to: menu)
        return menu
    }

    private static func add(_ title: String, _ items: [NSMenuItem], to menu: NSMenu) {
        let submenu = NSMenu(title: title)
        submenu.items = items
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = submenu
        menu.addItem(holder)
    }

    private static func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        NSMenuItem(title: title, action: action, keyEquivalent: key)
    }
}
