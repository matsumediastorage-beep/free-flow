import AppKit
import SwiftUI

// The window's frame: the sidebar on the left and the screen beside it. It only
// draws what it is given; nothing here reads the app's state.

/// The screens the sidebar switches between, in the order it lists them.
enum Panel: String, CaseIterable, Identifiable {
    case home, history, words, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .home: return "Home"
        case .history: return "History"
        case .words: return "Words"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .history: return "clock.arrow.circlepath"
        case .words: return "character.book.closed"
        case .settings: return "gearshape"
        }
    }
}

/// Everything the sidebar shows besides the screens themselves.
struct SidebarState {
    var readiness: Readiness
    var hotkeyName: String
    var missing: [Permission]
    /// The release number, or "" when the app isn't running from a bundle.
    var version: String
    /// Drawn in place of the app's own icon.
    var logo: NSImage? = nil

    var statusTitle: String {
        switch readiness {
        case .ready: return "Ready"
        case .loading: return "Getting ready…"
        case .failed: return "Not ready"
        }
    }

    /// The line under the status: what to do now. The key is named only
    /// where holding it would do something.
    var statusDetail: String {
        switch readiness {
        case .ready: return "Hold \(hotkeyName) to talk"
        case .loading(.loading): return "Downloading the speech model. \(SetupCopy.keepOpen)"
        case .loading(.warming): return "Dictation works once this says Ready."
        case .loading(.takingLong): return "\(SetupCopy.reason) \(SetupCopy.keepOpen)"
        case .failed:
            // Without the permissions the key isn't listened for at all.
            return missing.isEmpty
                ? "The speech model didn't load. Hold \(hotkeyName) to try again."
                : "The speech model didn't load."
        }
    }

    var versionLine: String? {
        version.isEmpty ? nil : "Version \(version)"
    }
}

// MARK: - Rows

/// One screen in the sidebar.
struct SidebarRow: View {
    private let title: String
    private let symbol: String
    private let isSelected: Bool
    private let action: () -> Void

    init(title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isSelected = isSelected
        self.action = action
    }

    private let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

    var body: some View {
        Button(action: action) {
            SidebarRowLabel(
                title: title, symbol: symbol, color: color,
                weight: isSelected ? .medium : .regular
            )
            .background {
                if isSelected {
                    Theme.rowSelected
                        .overlay(alignment: .top) { Color.white.opacity(0.06).frame(height: 1) }
                        .clipShape(shape)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var color: Color { isSelected ? Theme.textPrimary : Theme.textSecondary }
}

/// Opens the setup sheet, and says how many permissions are still missing.
private struct FinishSetupRow: View {
    let missingCount: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SidebarRowLabel(
                title: "Finish setup", symbol: "exclamationmark.triangle",
                color: Theme.textPrimary, symbolColor: Theme.warning, count: missingCount
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Finish setup")
        .accessibilityValue("\(missingCount) missing")
    }
}

/// What every sidebar row has in common. The symbol is the title's colour
/// unless it is given its own.
private struct SidebarRowLabel: View {
    let title: String
    let symbol: String
    let color: Color
    var weight: Theme.UIWeight = .regular
    var symbolColor: Color?
    var count: Int?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                // At this size the widest of them is 15 wide.
                .font(Theme.symbol(13))
                .foregroundStyle(symbolColor ?? color)
                // Symbols differ in width; one width for all lines the titles up.
                .frame(width: 15)
            Text(title)
                .font(Theme.ui(13, weight: weight))
                .foregroundStyle(color)
            Spacer(minLength: 0)
            if let count {
                Text("\(count)")
                    .font(Theme.ui(12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 28)
    }
}

// MARK: - Sidebar

/// The app's name, the screens, and whether it is ready to listen.
struct SidebarView: View {
    private let state: SidebarState
    @Binding private var selection: Panel
    private let onFinishSetup: () -> Void

    init(state: SidebarState, selection: Binding<Panel>, onFinishSetup: @escaping () -> Void) {
        self.state = state
        self._selection = selection
        self.onFinishSetup = onFinishSetup
    }

    /// Room for the close, minimise and zoom buttons. Fixed, so that a picture,
    /// which has no title bar, is laid out like the real window.
    private static let trafficLightHeight: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 16)
            VStack(spacing: 1) {
                if !state.missing.isEmpty {
                    FinishSetupRow(missingCount: state.missing.count, action: onFinishSetup)
                }
                ForEach(Panel.allCases) { panel in
                    SidebarRow(
                        title: panel.title, symbol: panel.symbol, isSelected: panel == selection
                    ) {
                        selection = panel
                    }
                }
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(.top, Self.trafficLightHeight + 16)
        .padding(.bottom, 14)
        .padding(.horizontal, 10)
    }

    private var header: some View {
        HStack(spacing: 8) {
            AppLogo(size: 28, image: state.logo)
            VStack(alignment: .leading, spacing: 0) {
                Text(AppInfo.name)
                    .font(Theme.ui(13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                if let versionLine = state.versionLine {
                    Text(versionLine)
                        .font(Theme.ui(10.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    private var statusColor: Color {
        switch state.readiness {
        case .ready: return Theme.ready
        case .loading: return Theme.textTertiary
        case .failed: return Theme.warning
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(state.statusTitle)
                        .font(Theme.ui(12, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                }
                Text(state.statusDetail)
                    .font(Theme.ui(11.5))
                    .foregroundStyle(Theme.textTertiary)
                    // The long wait's line wraps, and must not be cut short.
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 12)
            .padding(.horizontal, 8)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Window

/// The whole window: the sidebar, then whichever screen is showing.
///
/// Both backgrounds run under the transparent title bar, so a screen measures
/// its top padding from the window's top edge.
struct WindowLayout<Detail: View>: View {
    private let sidebar: SidebarState
    @Binding private var selection: Panel
    private let onFinishSetup: () -> Void
    private let detail: Detail

    init(
        sidebar: SidebarState, selection: Binding<Panel>, onFinishSetup: @escaping () -> Void,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar
        self._selection = selection
        self.onFinishSetup = onFinishSetup
        self.detail = detail()
    }

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(state: sidebar, selection: $selection, onFinishSetup: onFinishSetup)
                .frame(width: 208)
                .frame(maxHeight: .infinity)
                .background(Theme.sidebarBase)
                .overlay(alignment: .trailing) { Theme.hairline.frame(width: 1) }
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Theme.windowBase)
        }
        .ignoresSafeArea(.container, edges: .top)
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
    }
}
