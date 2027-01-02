import SwiftUI

/// The Words screen: the names and terms dictation should spell right. It only
/// draws what it is given; `WordsView` supplies that.
struct WordsContent: View {
    private let words: [String]
    @Binding private var draft: String
    private let notice: String?
    private let onAdd: () -> Void
    private let onRemove: (String) -> Void
    private let onOpenSettings: () -> Void

    /// `draft` is what is typed in the add field. `notice` says why the words
    /// are not being used, when they are not.
    init(
        words: [String], draft: Binding<String>, notice: String?,
        onAdd: @escaping () -> Void,
        onRemove: @escaping (String) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.words = words
        self._draft = draft
        self.notice = notice
        self.onAdd = onAdd
        self.onRemove = onRemove
        self.onOpenSettings = onOpenSettings
    }

    private static let sidePadding: CGFloat = 48

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Words")
                    .font(Theme.ui(20, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let notice {
                    NoticeBox(text: notice, onOpenSettings: onOpenSettings)
                }
                VStack(alignment: .leading, spacing: 8) {
                    InputField("Add a word or name, e.g. Supabase", text: $draft, onSubmit: onAdd)
                    Text("Press Return to add. Paste a comma-separated list to add several.")
                        .font(Theme.ui(11.5))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 36)
            .padding(.horizontal, Self.sidePadding)
            .padding(.bottom, 12)
            if words.isEmpty {
                Text("No words yet. Add the names and terms the speech model gets wrong.")
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Self.sidePadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(words, id: \.self) { word in
                    WordRow(word: word) { onRemove(word) }
                        .overlay(alignment: .top) { Hairline() }
                }
                Hairline()
            }
            .padding(.top, 12)
            .padding(.horizontal, Self.sidePadding)
            .padding(.bottom, 24)
        }
    }
}

/// Why the words are not being used, and where to change that.
private struct NoticeBox: View {
    let text: String
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(Theme.symbol(14))
                .foregroundStyle(Theme.warning)
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Open Settings", action: onOpenSettings)
                .buttonStyle(SecondaryButtonStyle())
                .fixedSize()
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        }
    }
}

private struct WordRow: View {
    let word: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(word)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            IconButton(
                systemName: "trash", help: "Remove \(word)", isDestructive: true, action: onRemove)
        }
        .frame(height: 40)
    }
}
