import AppKit
import SwiftUI

/// The Home screen: how to dictate, the last thing you said, and the few
/// before it. It only draws what it is given; `HomeView` supplies that.
struct HomeContent: View {
    private let model: HomeModel
    private let hotkeyName: String
    private let copiedID: UUID?
    private let notice: String?
    private let onCopy: (DictationEntry) -> Void
    private let onPasteAgain: (DictationEntry) -> Void
    private let onOpenHistory: () -> Void
    private let note: RenameNote?
    private let onDismissNote: () -> Void
    private let onTurnOnLaunchAtLogin: () -> Void

    /// `copiedID` is the dictation to mark as just copied. `notice` is a line
    /// shown under the card's buttons. `note` is the one about the app's new name,
    /// above everything else.
    init(
        model: HomeModel, hotkeyName: String, copiedID: UUID? = nil, notice: String? = nil,
        onCopy: @escaping (DictationEntry) -> Void,
        onPasteAgain: @escaping (DictationEntry) -> Void,
        onOpenHistory: @escaping () -> Void,
        note: RenameNote? = nil,
        onDismissNote: @escaping () -> Void = {},
        onTurnOnLaunchAtLogin: @escaping () -> Void = {}
    ) {
        self.model = model
        self.hotkeyName = hotkeyName
        self.copiedID = copiedID
        self.notice = notice
        self.onCopy = onCopy
        self.onPasteAgain = onPasteAgain
        self.onOpenHistory = onOpenHistory
        self.note = note
        self.onDismissNote = onDismissNote
        self.onTurnOnLaunchAtLogin = onTurnOnLaunchAtLogin
    }

    private static let sidePadding: CGFloat = 48

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let note {
                        RenameNoteBox(
                            note: note, onDismiss: onDismissNote,
                            onTurnOnLaunchAtLogin: onTurnOnLaunchAtLogin
                        )
                        .padding(.bottom, 16)
                    }
                    title
                    Text("Let go, and your words land wherever the cursor is.")
                        .font(Theme.ui(13))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.top, 6)
                    card.padding(.top, 22)
                    if !model.earlier.isEmpty {
                        earlier.padding(.top, 24)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 36)
                .padding(.horizontal, Self.sidePadding)
                // Room for the card's shadow, and between the last row and the summary.
                .padding(.bottom, 24)
            }
            if let summary = model.summary {
                Text(summary)
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.top, 12)
                    .padding(.horizontal, Self.sidePadding)
                    .padding(.bottom, 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var title: some View {
        HStack(spacing: 8) {
            Text("Hold")
            KeyCap(hotkeyName)
            Text("and talk")
        }
        .font(Theme.ui(20, weight: .medium))
        .foregroundStyle(Theme.textPrimary)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Last dictation

    @ViewBuilder
    private var card: some View {
        if let latest = model.latest {
            LatestCard(
                entry: latest, caption: model.cardCaption ?? "",
                collapsedLineLimit: model.needsExpand ? HomeModel.collapsedLineLimit : nil,
                isCopied: copiedID == latest.id, notice: notice,
                onCopy: { onCopy(latest) }, onPasteAgain: { onPasteAgain(latest) }
            )
            // A new dictation starts collapsed, with its changes hidden.
            .id(latest.id)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                SmallCaption(text: "Nothing dictated yet")
                Text(
                    "Hold \(hotkeyName) in any app and talk. The last thing you said shows up here, ready to copy."
                )
                .modifier(DictatedText())
            }
            .modifier(RaisedBox())
        }
    }

    // MARK: - Earlier

    private var earlier: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.earlierHeading)
                    .font(Theme.ui(12, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("See all in History", action: onOpenHistory)
                    .buttonStyle(QuietButtonStyle())
            }
            .padding(.bottom, 8)
            ForEach(model.earlier) { entry in
                EarlierRow(
                    text: entry.finalText.onOneLine, caption: model.rowCaption(for: entry),
                    isCopied: copiedID == entry.id
                ) {
                    onCopy(entry)
                }
                .overlay(alignment: .top) { Hairline() }
            }
            Hairline()
        }
    }
}

// MARK: - Note

/// The one-time note about the app's new name.
private struct RenameNoteBox: View {
    let note: RenameNote
    let onDismiss: () -> Void
    let onTurnOnLaunchAtLogin: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(RenameNote.text)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if note.offersLaunchAtLogin {
                    Button("Turn on launch at login", action: onTurnOnLaunchAtLogin)
                        .buttonStyle(SecondaryButtonStyle())
                }
                Button("Got it", action: onDismiss)
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .modifier(NoticeFrame())
    }
}

// MARK: - Card

/// The newest dictation, with its two actions.
private struct LatestCard: View {
    let entry: DictationEntry
    let caption: String
    /// Nil when the text is short enough to always show in full.
    let collapsedLineLimit: Int?
    let isCopied: Bool
    let notice: String?
    let onCopy: () -> Void
    let onPasteAgain: () -> Void

    @State private var isExpanded = false
    @State private var showsChanges = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SmallCaption(text: caption)
            text
                .lineLimit(isExpanded ? nil : collapsedLineLimit)
                .textSelection(.enabled)
                .modifier(DictatedText())
                .padding(.top, 8)
            textControls
            HStack(spacing: 8) {
                Button(action: onCopy) {
                    Label(
                        isCopied ? "Copied" : "Copy",
                        systemImage: isCopied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Paste again", action: onPasteAgain)
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, 16)
            if let notice {
                Text(notice)
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
        .modifier(RaisedBox())
    }

    @ViewBuilder
    private var text: some View {
        if showsChanges {
            DiffText(raw: entry.rawText, final: entry.finalText)
        } else {
            Text(entry.finalText)
        }
    }

    /// What changes how the text is shown, when there is anything to change.
    @ViewBuilder
    private var textControls: some View {
        let fixes = WordDiff.changeCount(from: entry.rawText, to: entry.finalText)
        if collapsedLineLimit != nil || fixes > 0 {
            HStack(spacing: 14) {
                if collapsedLineLimit != nil {
                    Button(isExpanded ? "Show less" : "Show all") { isExpanded.toggle() }
                }
                if fixes > 0 {
                    FixesButton(count: fixes, isShowing: $showsChanges)
                }
            }
            .buttonStyle(QuietButtonStyle())
            .padding(.top, 8)
        }
    }
}

private struct SmallCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.ui(12))
            .foregroundStyle(Theme.textSecondary)
    }
}

/// How the card sets what was said: larger than the rest, in lines short
/// enough to read.
private struct DictatedText: ViewModifier {
    private static let size: CGFloat = 16
    private static let lineHeight: CGFloat = 24

    /// SwiftUI adds spacing to the font's own line height, so take that off.
    private static let lineSpacing = max(
        0, lineHeight - NSLayoutManager().defaultLineHeight(for: Theme.uiNSFont(size)))

    func body(content: Content) -> some View {
        content
            .font(Theme.ui(Self.size))
            .lineSpacing(Self.lineSpacing)
            .foregroundStyle(Theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 640, alignment: .leading)
    }
}

private struct RaisedBox: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 18)
            .padding(.horizontal, 20)
            .background {
                Theme.cardGradient
                    // Just inside the edge, which is drawn over the top point.
                    .overlay(alignment: .top) {
                        Color.white.opacity(0.06).frame(height: 1).padding(.top, 1)
                    }
                    .clipShape(shape)
                    // A radius is half of a blur of 28.
                    .shadow(color: .black.opacity(0.3), radius: 14, y: 12)
            }
            .overlay { shape.strokeBorder(Theme.border, lineWidth: 1) }
    }
}

// MARK: - Rows

/// One of the dictations before the last. Clicking anywhere on it copies it.
private struct EarlierRow: View {
    let text: String
    let caption: String
    let isCopied: Bool
    let onCopy: () -> Void

    var body: some View {
        Button(action: onCopy) {
            HStack(spacing: 14) {
                Text(text)
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.textPrimary)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(caption)
                    .font(Theme.ui(11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize()
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(Theme.symbol(14))
                    .foregroundStyle(isCopied ? Theme.accent : Theme.textTertiary)
                    .contentTransition(.symbolEffect(.replace))
                    // The two symbols differ in width; the captions should not move.
                    .frame(width: 18)
            }
            .lineLimit(1)
            .frame(height: 40)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copy: \(text)")
        .accessibilityValue(isCopied ? "Copied" : caption)
    }
}
