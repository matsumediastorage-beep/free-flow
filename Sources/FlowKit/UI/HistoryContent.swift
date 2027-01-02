import SwiftUI

/// The History screen: a search field, then every dictation under its day. It
/// only draws what it is given; `HistoryListView` supplies that.
///
/// Times are read with the environment's calendar and locale.
struct HistoryContent: View {
    private let isEmpty: Bool
    private let groups: [HistoryGroup]
    @Binding private var query: String
    private let copiedID: UUID?
    private let onCopy: (DictationEntry) -> Void
    private let onPaste: (DictationEntry) -> Void
    private let onTogglePin: (DictationEntry) -> Void
    private let onDelete: (DictationEntry) -> Void

    /// `isEmpty` means there is no history at all; `groups` is what matches
    /// `query`. `copiedID` is the dictation to mark as just copied.
    init(
        isEmpty: Bool, groups: [HistoryGroup], query: Binding<String>, copiedID: UUID?,
        onCopy: @escaping (DictationEntry) -> Void,
        onPaste: @escaping (DictationEntry) -> Void,
        onTogglePin: @escaping (DictationEntry) -> Void,
        onDelete: @escaping (DictationEntry) -> Void
    ) {
        self.isEmpty = isEmpty
        self.groups = groups
        self._query = query
        self.copiedID = copiedID
        self.onCopy = onCopy
        self.onPaste = onPaste
        self.onTogglePin = onTogglePin
        self.onDelete = onDelete
    }

    private static let sidePadding: CGFloat = 48

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text("History")
                    .font(Theme.ui(20, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                InputField(
                    "Search dictations", text: $query, symbol: "magnifyingglass",
                    clearLabel: "Clear search")
            }
            .padding(.top, 36)
            .padding(.horizontal, Self.sidePadding)
            .padding(.bottom, 12)
            if isEmpty {
                message("No dictations yet", "Hold your dictation key anywhere and start talking.")
            } else if groups.isEmpty {
                message("No dictations match “\(query)”.")
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { group in
                    Text(group.title)
                        .font(Theme.ui(12, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, group.id == groups.first?.id ? 12 : 24)
                        .padding(.bottom, 8)
                    ForEach(group.entries) { entry in
                        HistoryRow(
                            entry: entry,
                            isCopied: copiedID == entry.id,
                            onCopy: { onCopy(entry) },
                            onPaste: { onPaste(entry) },
                            onTogglePin: { onTogglePin(entry) },
                            onDelete: { onDelete(entry) }
                        )
                        .overlay(alignment: .top) { Hairline() }
                    }
                    Hairline()
                }
            }
            .padding(.horizontal, Self.sidePadding)
            .padding(.bottom, 24)
        }
    }

    /// What fills the screen when there is nothing to list.
    private func message(_ title: String, _ detail: String? = nil) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(Theme.ui(13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
            if let detail {
                Text(detail)
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Self.sidePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Rows

/// One dictation: all of its text, where and when it was said, and what can be
/// done with it.
struct HistoryRow: View {
    private let entry: DictationEntry
    private let isCopied: Bool
    private let onCopy: () -> Void
    private let onPaste: () -> Void
    private let onTogglePin: () -> Void
    private let onDelete: () -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    @State private var isHovering: Bool
    @State private var showsChanges = false
    @FocusState private var focusedButton: RowButton?

    /// In the order they stand in the row.
    enum RowButton: CaseIterable { case pin, paste, delete, copy }

    /// `isHovering` is whether the pointer starts out over the row, so that a
    /// test can compare the two.
    init(
        entry: DictationEntry, isCopied: Bool, isHovering: Bool = false,
        onCopy: @escaping () -> Void,
        onPaste: @escaping () -> Void,
        onTogglePin: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.entry = entry
        self.isCopied = isCopied
        self._isHovering = State(initialValue: isHovering)
        self.onCopy = onCopy
        self.onPaste = onPaste
        self.onTogglePin = onTogglePin
        self.onDelete = onDelete
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                text
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                meta
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Taller than a line of text; this centres them on the first one.
            buttons.padding(.top, -3)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 40)
        .contentShape(.rect)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
    }

    @ViewBuilder
    private var text: some View {
        if showsChanges {
            DiffText(raw: entry.rawText, final: entry.finalText)
        } else {
            Text(entry.finalText)
        }
    }

    private var meta: some View {
        let fixes = WordDiff.changeCount(from: entry.rawText, to: entry.finalText)
        return HStack(spacing: 8) {
            Text(time)
            if let app = entry.appName {
                Text("·")
                Text(app)
            }
            Text("·")
            Text(Self.words(entry.wordCount))
            if fixes > 0 {
                FixesButton(
                    count: fixes, isShowing: $showsChanges.animation(.snappy(duration: 0.2)))
            }
        }
        .font(Theme.ui(11.5))
        .foregroundStyle(Theme.textTertiary)
    }

    static func words(_ count: Int) -> String {
        "\(count) \(count == 1 ? "word" : "words")"
    }

    private var time: String {
        entry.createdAt.formatted(
            Date.FormatStyle(
                date: .omitted, time: .shortened,
                locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    /// All four always have their place, so nothing moves when they show.
    private var buttons: some View {
        HStack(spacing: 2) {
            place(
                .pin,
                IconButton(
                    systemName: entry.isPinned ? "pin.fill" : "pin",
                    help: entry.isPinned ? "Unpin" : "Pin",
                    isActive: entry.isPinned,
                    action: onTogglePin))
            place(.paste, IconButton(systemName: "text.insert", help: "Paste into last app", action: onPaste))
            place(.delete, IconButton(systemName: "trash", help: "Delete", isDestructive: true, action: onDelete))
            place(
                .copy,
                IconButton(
                    systemName: isCopied ? "checkmark" : "doc.on.doc",
                    help: "Copy",
                    isActive: isCopied,
                    action: onCopy))
        }
    }

    /// Shows a button and lets it take clicks, or neither. A hidden one is never
    /// quite at opacity 0, and is not disabled, either of which would also take
    /// it away from VoiceOver or the keyboard.
    private func place(_ button: RowButton, _ icon: IconButton) -> some View {
        let isShown = Self.shows(
            button, isPinned: entry.isPinned, isHovering: isHovering, focusedButton: focusedButton)
        return icon
            .focused($focusedButton, equals: button)
            .opacity(isShown ? 1 : 0.001)
            .allowsHitTesting(isShown)
    }

    /// Whether a button is shown, which is also whether a click can press it.
    /// Copy always is, and so is the pin of a pinned row. The rest are while the
    /// pointer is over the row, or the keyboard is on any of its buttons.
    nonisolated static func shows(
        _ button: RowButton, isPinned: Bool, isHovering: Bool, focusedButton: RowButton?
    ) -> Bool {
        if isHovering || focusedButton != nil { return true }
        switch button {
        case .pin: return isPinned
        case .paste, .delete: return false
        case .copy: return true
        }
    }
}
