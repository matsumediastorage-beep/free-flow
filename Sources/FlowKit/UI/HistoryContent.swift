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
                SearchField(query: $query)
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

// MARK: - Search

private struct SearchField: View {
    @Binding var query: String

    @FocusState private var isFocused: Bool

    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(Theme.symbol(13))
                .foregroundStyle(Theme.textTertiary)
                .accessibilityHidden(true)
            TextField(
                "Search dictations", text: $query,
                prompt: Text("Search dictations").foregroundStyle(Theme.textTertiary)
            )
            .textFieldStyle(.plain)
            .font(Theme.ui(13))
            .foregroundStyle(Theme.textPrimary)
            .focused($isFocused)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Theme.controlFill, in: shape)
        .overlay { shape.strokeBorder(Theme.controlBorder, lineWidth: 1) }
        // The whole box is the field, not only its line of text.
        .contentShape(shape)
        .onTapGesture { isFocused = true }
    }
}

// MARK: - Rows

/// One dictation: all of its text, where and when it was said, and what can be
/// done with it.
private struct HistoryRow: View {
    let entry: DictationEntry
    let isCopied: Bool
    let onCopy: () -> Void
    let onPaste: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    @State private var isHovering = false
    @State private var showsChanges = false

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
            Text("\(entry.wordCount) words")
            if fixes > 0 {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { showsChanges.toggle() }
                } label: {
                    Label {
                        Text(showsChanges ? "Hide changes" : "\(fixes) \(fixes == 1 ? "fix" : "fixes")")
                    } icon: {
                        Image(systemName: "sparkles").font(Theme.symbol(11.5))
                    }
                    // The style's own size is for a link on its own line.
                    .font(Theme.ui(11.5))
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
        .font(Theme.ui(11.5))
        .foregroundStyle(Theme.textTertiary)
    }

    private var time: String {
        entry.createdAt.formatted(
            Date.FormatStyle(
                date: .omitted, time: .shortened,
                locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            if entry.isPinned || isHovering {
                IconButton(
                    systemName: entry.isPinned ? "pin.fill" : "pin",
                    help: entry.isPinned ? "Unpin" : "Pin",
                    isActive: entry.isPinned,
                    action: onTogglePin
                )
            }
            if isHovering {
                IconButton(systemName: "text.insert", help: "Paste into last app", action: onPaste)
                IconButton(
                    systemName: "trash", help: "Delete", isDestructive: true, action: onDelete)
            }
            IconButton(
                systemName: isCopied ? "checkmark" : "doc.on.doc",
                help: "Copy",
                isActive: isCopied,
                action: onCopy
            )
        }
    }
}
