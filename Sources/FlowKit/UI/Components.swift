import AppKit
import SwiftUI

// The small pieces every screen is built from. They only draw what they are
// given; nothing here reads the app's state.

// MARK: - Logo

/// The app icon, or the picture it is given instead.
struct AppLogo: View {
    private let size: CGFloat
    private let image: NSImage?

    init(size: CGFloat, image: NSImage? = nil) {
        self.size = size
        self.image = image
    }

    var body: some View {
        Image(nsImage: image ?? NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// The one main action on a screen: a light box with dark text.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(13, weight: .medium))
            .foregroundStyle(Theme.windowBase)
            .modifier(ButtonBox(fill: Theme.textPrimary))
            .modifier(ButtonDimming(isPressed: configuration.isPressed))
    }
}

/// Any other action: a dark box with an edge.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(13))
            .foregroundStyle(Theme.textPrimary)
            .modifier(ButtonBox(fill: Theme.controlFill, edge: Theme.controlBorder))
            .modifier(ButtonDimming(isPressed: configuration.isPressed))
    }
}

/// An action that reads like a link: "See all in History", "Show all", "3 fixes".
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.ui(12))
            .foregroundStyle(Theme.accent)
            .contentShape(.rect)
            .modifier(ButtonDimming(isPressed: configuration.isPressed))
    }
}

/// The box the main and secondary buttons share.
private struct ButtonBox: ViewModifier {
    let fill: Color
    var edge: Color = .clear

    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    func body(content: Content) -> some View {
        content
            .labelStyle(ButtonLabelStyle())
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(edge, lineWidth: 1) }
            .contentShape(shape)
    }
}

private struct ButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(Theme.symbol(14))
            configuration.title
        }
    }
}

private struct ButtonDimming: ViewModifier {
    let isPressed: Bool
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.opacity(!isEnabled ? 0.4 : isPressed ? 0.6 : 1)
    }
}

/// A small symbol that is a button. `help` is its tooltip and what VoiceOver says.
struct IconButton: View {
    private let systemName: String
    private let help: String
    private let isDestructive: Bool
    private let isActive: Bool
    private let action: () -> Void

    @State private var isHovering = false

    /// `isActive` marks a state rather than an action: a copied tick, a pinned pin.
    init(
        systemName: String, help: String, isDestructive: Bool = false, isActive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.help = help
        self.isDestructive = isDestructive
        self.isActive = isActive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(Theme.symbol(14))
                .foregroundStyle(color)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }

    private var color: Color {
        if isActive { return Theme.accent }
        guard isHovering else { return Theme.textTertiary }
        return isDestructive ? Theme.danger : Theme.textPrimary
    }
}

/// Shows or hides what the cleanup changed in a dictation.
struct FixesButton: View {
    private let count: Int
    @Binding private var isShowing: Bool

    init(count: Int, isShowing: Binding<Bool>) {
        self.count = count
        self._isShowing = isShowing
    }

    static func title(count: Int, isShowing: Bool) -> String {
        if isShowing { return "Hide changes" }
        return "\(count) \(count == 1 ? "fix" : "fixes")"
    }

    var body: some View {
        Button(Self.title(count: count, isShowing: isShowing)) { isShowing.toggle() }
            .buttonStyle(QuietButtonStyle())
    }
}

// MARK: - Text box

/// A one-line text box, with a symbol in front if it is given one.
struct InputField: View {
    private let prompt: String
    @Binding private var text: String
    private let symbol: String?
    private let isSecure: Bool
    /// What VoiceOver calls the field.
    let spokenLabel: String
    private let clearLabel: String?
    private let onSubmit: () -> Void

    @FocusState private var isFocused: Bool
    /// True while an input method (Japanese, for one) is showing text in the
    /// field that isn't in `text` yet.
    @State private var isComposing = false

    /// `isSecure` shows dots for what is typed. `onSubmit` runs when Return is
    /// pressed. VoiceOver says the prompt, unless it is given an
    /// `accessibilityLabel` to say instead. With a `clearLabel`, which VoiceOver
    /// says too, a button that empties the box shows while there is text in it.
    init(
        _ prompt: String, text: Binding<String>, symbol: String? = nil, isSecure: Bool = false,
        accessibilityLabel: String? = nil, clearLabel: String? = nil,
        onSubmit: @escaping () -> Void = {}
    ) {
        self.prompt = prompt
        self._text = text
        self.symbol = symbol
        self.isSecure = isSecure
        self.spokenLabel = accessibilityLabel ?? prompt
        self.clearLabel = clearLabel
        self.onSubmit = onSubmit
    }

    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .font(Theme.symbol(13))
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityHidden(true)
            }
            field
                .textFieldStyle(.plain)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.textPrimary)
                .focused($isFocused)
                .onSubmit(onSubmit)
                .accessibilityLabel(spokenLabel)
                .background(alignment: .leading) { hint }
            if let clearLabel, !text.isEmpty {
                IconButton(systemName: "xmark.circle.fill", help: clearLabel) {
                    text = ""
                    isFocused = true
                }
                // The symbol, not its larger click area, is 10 in from the edge.
                .padding(.trailing, -5)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Theme.controlFill, in: shape)
        .overlay { shape.strokeBorder(Theme.controlBorder, lineWidth: 1) }
        // The whole box is the field, not only its line of text.
        .contentShape(shape)
        .onTapGesture { isFocused = true }
        // Composing text moves the cursor, which is the only sign of it.
        .onReceive(
            NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)
        ) { notification in
            guard isFocused, let editor = notification.object as? NSTextView else { return }
            isComposing = editor.hasMarkedText()
        }
    }

    @ViewBuilder
    private var field: some View {
        if isSecure {
            SecureField("", text: $text)
        } else {
            TextField("", text: $text)
        }
    }

    /// Drawn here because a colour set on the field's own `prompt:` is ignored:
    /// that hint comes out nearly as bright as typed text.
    @ViewBuilder
    private var hint: some View {
        if text.isEmpty, !isComposing {
            Text(prompt)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Small marks

/// A key's name, drawn as a key.
struct KeyCap: View {
    private let label: String

    init(_ label: String) {
        self.label = label
    }

    private let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)

    var body: some View {
        Text(label)
            .font(Theme.ui(12.5, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .padding(.vertical, 2)
            .padding(.horizontal, 8)
            .background(Theme.cardTop, in: shape)
            .overlay { shape.strokeBorder(Theme.controlBorder, lineWidth: 1) }
    }
}

/// The line between rows.
struct Hairline: View {
    var body: some View {
        Theme.hairline.frame(height: 1)
    }
}

/// The box around a notice at the top of a screen: an edge and no fill.
struct NoticeFrame: ViewModifier {
    var verticalPadding: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(.vertical, verticalPadding)
            .padding(.horizontal, 14)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            }
    }
}

// MARK: - Settings

/// A heading, its rows, and a line of small print under them.
struct SettingsSection<Content: View>: View {
    private let title: String
    private let footer: String?
    private let content: Content

    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Theme.ui(12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            content
            if let footer {
                Text(footer)
                    .font(Theme.ui(11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One setting: what it is on the left, its control on the right.
struct SettingsRow<Control: View>: View {
    private let title: String
    private let detail: String?
    private let control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        layout
            .frame(minHeight: 40)
            .overlay(alignment: .bottom) { Hairline() }
    }

    @ViewBuilder
    private var layout: some View {
        if detail == nil {
            sideBySide
        } else {
            // A wide control in a small window would squeeze the detail into a
            // column a word or two across, so there it goes underneath.
            ViewThatFits(in: .horizontal) {
                sideBySide
                VStack(alignment: .leading, spacing: 0) {
                    text.padding(.top, 8)
                    styledControl.padding(.top, 3).padding(.bottom, 5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var sideBySide: some View {
        HStack(spacing: 14) {
            text
                // The ideal is what has to fit for the two to share a line.
                .frame(idealWidth: 200, maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            // Less room than the text gets, so a 30-point button still fits a 40-point row.
            styledControl
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Theme.ui(13))
                .foregroundStyle(Theme.textPrimary)
            if let detail {
                Text(detail)
                    .font(Theme.ui(11.5))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var styledControl: some View {
        control
            .font(Theme.ui(13))
            .padding(.vertical, 5)
    }
}

/// What a `Callout` is telling you, shown by its symbol's colour.
enum CalloutTone {
    case info, good, warning

    fileprivate var color: Color {
        switch self {
        case .info: Theme.textSecondary
        case .good: Theme.ready
        case .warning: Theme.warning
        }
    }
}

/// A note inside a settings section: something worth knowing that doesn't
/// need an alert.
struct Callout<Accessory: View>: View {
    private let symbol: String
    private let tone: CalloutTone
    private let title: String
    private let detail: String
    private let accessory: Accessory

    init(
        symbol: String, tone: CalloutTone, title: String, detail: String,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.symbol = symbol
        self.tone = tone
        self.title = title
        self.detail = detail
        self.accessory = accessory()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol)
                    .font(Theme.symbol(14))
                    .foregroundStyle(tone.color)
                    // As wide as the widest symbol used, so that the titles of
                    // stacked callouts line up.
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(Theme.ui(13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(Theme.ui(12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    accessory.padding(.top, 6)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            Hairline()
        }
    }
}

// MARK: - Diff

/// The pasted text with the AI's changes marked: added or corrected words
/// highlighted, dropped words (the ums, the misheard version) struck through.
struct DiffText: View {
    let raw: String
    let final: String

    var body: some View {
        Text(attributed)
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        let pieces = WordDiff.pieces(from: raw, to: final)
        for (index, piece) in pieces.enumerated() {
            if index > 0 { result += AttributedString(" ") }
            switch piece {
            case .same(let word):
                result += AttributedString(word)
            case .added(let word):
                var part = AttributedString(word)
                part[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = Theme.accent
                part[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] =
                    Theme.accent.opacity(0.14)
                result += part
            case .removed(let word):
                var part = AttributedString(word)
                part[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] =
                    Theme.textTertiary
                part[AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute.self] =
                    Text.LineStyle(pattern: .solid)
                result += part
            }
        }
        return result
    }
}
