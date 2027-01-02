import Foundation

/// What the menu bar item's menu lists, top to bottom. `MenuBarController`
/// turns each item into a real menu item.
struct MenuModel: Equatable {

    enum Item: Equatable {
        /// A greyed-out line.
        case note(String)
        case grant(Permission)
        case separator
        case copyLast, pasteLast
        /// The greyed-out "Recent" above the recent dictations.
        case recentHeading
        case recent(id: UUID, title: String)
        case open, quit
    }

    /// Characters a person sees, counting the "…".
    static let titleLimit = 48

    let items: [Item]

    init(
        missing: [Permission],
        readiness: Readiness,
        hotkeyName: String,
        handsFree: Bool,
        entries: [DictationEntry]
    ) {
        items =
            Self.status(
                missing: missing, readiness: readiness, hotkeyName: hotkeyName,
                handsFree: handsFree)
            + [.separator]
            + Self.dictations(entries)
            + [.open, .separator, .quit]
    }

    /// The text on one line, cut to `titleLimit`.
    static func title(for text: String) -> String {
        let line = text.onOneLine
        guard line.count > titleLimit else { return line }
        return line.prefix(titleLimit - 1) + "…"
    }

    private static func status(
        missing: [Permission], readiness: Readiness, hotkeyName: String, handsFree: Bool
    ) -> [Item] {
        var items: [Item] = []
        if !missing.isEmpty {
            items.append(
                .note("Setup needed — \(missing.count) permission\(missing.count == 1 ? "" : "s")"))
            items += missing.map(Item.grant)
        }

        // Told of the model itself, not of what the pill shows: a notice over
        // the pill must not bring back an invitation to hold the key. And the
        // key is named only where holding it would do something.
        switch readiness {
        case .ready:
            if missing.isEmpty { items.append(.note("Ready · hold \(hotkeyName) to dictate")) }
        case .loading(.loading(let fraction)):
            items.append(.note("Loading speech model… \(Int(fraction * 100))%"))
        case .loading(.warming):
            items.append(.note("Getting the speech model ready…"))
        case .loading(.takingLong):
            items.append(.note("Getting the speech model ready…"))
            items += SetupCopy.menu.map(Item.note)
        case .failed:
            items.append(.note("The speech model didn't load"))
            if missing.isEmpty { items.append(.note("Hold \(hotkeyName) to try again")) }
        }
        if handsFree {
            items.append(.note("Hands-free mode on"))
        }
        return items
    }

    /// The same latest and earlier dictations Home shows. Nothing at all with
    /// no history.
    private static func dictations(_ entries: [DictationEntry]) -> [Item] {
        let home = HomeModel(entries: entries, now: Date())
        guard home.latest != nil else { return [] }
        var items: [Item] = [.copyLast, .pasteLast]
        if !home.earlier.isEmpty {
            items.append(.recentHeading)
            items += home.earlier.map { .recent(id: $0.id, title: title(for: $0.finalText)) }
        }
        return items + [.separator]
    }
}
