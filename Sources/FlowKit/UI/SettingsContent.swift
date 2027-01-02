import SwiftUI

/// What the Settings screen shows that isn't itself a setting.
struct SettingsStatus {
    /// The last cleanup's result, or nil when there hasn't been one.
    var cleanup: CleanupStatus?
    /// Nil when Apple's model can be used.
    var onDeviceUnavailableReason: String?
    var launchAtLogin: Bool
}

/// What the button that clears history says, and what it asks before it does.
enum ClearHistoryWording {
    static let open = "Clear history…"
    static let title = "Clear history?"
    static let message = "Pinned dictations stay."
    static let confirm = "Clear history"
    static let cancel = "Cancel"
}

/// The Settings screen, in three groups: the dictation key, AI cleanup and
/// everything else. It only draws what it is given; `SettingsView` supplies that.
///
/// Times and numbers are read with the environment's calendar and locale.
struct SettingsContent: View {
    /// What "Test cleanup now" cleans up. A realistic messy dictation: fillers,
    /// a false start, a self-correction, and a homophone the model has to fix from context.
    static let testPhrase =
        "um so I wanted to to let you know that there meeting is on tuesday no wait thursday at like three thirty"

    @Bindable private var settings: Settings
    private let status: SettingsStatus
    @Binding private var apiKey: String
    private let testResult: String?
    private let isTesting: Bool
    private let onSaveKey: () -> Void
    private let onTestCleanup: () -> Void
    private let onOpenAppleIntelligence: () -> Void
    private let onSetLaunchAtLogin: (Bool) -> Void
    private let onClearHistory: () -> Void
    private let onSettingsChanged: () -> Void

    @State private var isAskingToClear = false

    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    /// `testResult` is what "Test cleanup now" made of the test phrase.
    /// `onSettingsChanged` runs after a change the running app has to act on.
    init(
        settings: Settings, status: SettingsStatus, apiKey: Binding<String>, testResult: String?,
        isTesting: Bool,
        onSaveKey: @escaping () -> Void,
        onTestCleanup: @escaping () -> Void,
        onOpenAppleIntelligence: @escaping () -> Void,
        onSetLaunchAtLogin: @escaping (Bool) -> Void,
        onClearHistory: @escaping () -> Void,
        onSettingsChanged: @escaping () -> Void
    ) {
        self.settings = settings
        self.status = status
        self._apiKey = apiKey
        self.testResult = testResult
        self.isTesting = isTesting
        self.onSaveKey = onSaveKey
        self.onTestCleanup = onTestCleanup
        self.onOpenAppleIntelligence = onOpenAppleIntelligence
        self.onSetLaunchAtLogin = onSetLaunchAtLogin
        self.onClearHistory = onClearHistory
        self.onSettingsChanged = onSettingsChanged
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Settings")
                    .font(Theme.ui(20, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                dictationKey
                cleanup
                general
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 36)
            .padding(.horizontal, 48)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Dictation key

    private var dictationKey: some View {
        SettingsSection(
            "Dictation key",
            footer: "Double-tap the same key for hands-free mode, then tap again to stop."
        ) {
            SettingsRow("Hold to talk") {
                Picker("Hold to talk", selection: $settings.hotkey) {
                    ForEach(Hotkey.allCases, id: \.self) { key in
                        Text(key.displayName).tag(key)
                    }
                }
                .modifier(RowPicker(style: .menu))
                .onChange(of: settings.hotkey) { _, _ in onSettingsChanged() }
            }
            SettingsRow("Hold delay") {
                HStack(spacing: 10) {
                    Slider(value: $settings.holdThreshold, in: 0.15...0.6, step: 0.05) {
                        Text("Hold delay")
                    }
                    .labelsHidden()
                    .frame(minWidth: 130, maxWidth: 200)
                    .onChange(of: settings.holdThreshold) { _, _ in onSettingsChanged() }
                    Text(seconds(settings.holdThreshold))
                        .font(Theme.ui(12).monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 42, alignment: .trailing)
                }
            }
            if settings.hotkey.needsTypingGuard {
                Callout(
                    symbol: "info.circle", tone: .info,
                    title: "\(settings.hotkey.displayName) is also how you type capitals.",
                    detail:
                        "\(AppInfo.name) waits out the hold delay and cancels the moment you press another key, so Shift+A still just types A. Right Option and Fn have no typing conflict at all."
                )
            }
        }
    }

    // MARK: - AI cleanup

    private var cleanup: some View {
        SettingsSection(
            "AI cleanup",
            footer:
                "Cleanup fixes words the speech model misheard, removes fillers, adds punctuation and applies spoken corrections. It only ever edits what you said; it will never answer a question you dictate. If Claude is slow or offline, \(AppInfo.name) falls back to Apple's model or the raw transcript, so it can never block your text."
        ) {
            SettingsRow("Clean up my speech", detail: settings.cleanupEngine.detail) {
                Picker("Clean up my speech", selection: $settings.cleanupEngine) {
                    ForEach(CleanupEngine.allCases, id: \.self) { engine in
                        Text(engine.title).tag(engine)
                    }
                }
                .modifier(RowPicker(style: .segmented))
                .onChange(of: settings.cleanupEngine) { _, _ in onSettingsChanged() }
            }
            switch settings.cleanupEngine {
            case .off:
                EmptyView()
            case .onDevice:
                onDeviceNote
                engineOptions
            case .claude:
                claudeKey
                engineOptions
            }
        }
    }

    /// The on-device model needs no configuration, so the only thing worth
    /// saying is whether macOS will actually hand it over.
    @ViewBuilder
    private var onDeviceNote: some View {
        if let reason = status.onDeviceUnavailableReason {
            Callout(
                symbol: "exclamationmark.triangle", tone: .warning,
                title: "The on-device model isn't available.",
                detail: Self.fallbackDetail(reason: reason)
            ) {
                Button("Open Apple Intelligence settings", action: onOpenAppleIntelligence)
                    .buttonStyle(SecondaryButtonStyle())
            }
        } else {
            Callout(
                symbol: "checkmark.seal", tone: .good,
                title: "Ready — no key, no cost, nothing leaves this Mac.",
                detail: "Apple Intelligence is on and the model is loaded. This works offline.")
        }
    }

    @ViewBuilder
    private var claudeKey: some View {
        SettingsRow("API key") {
            InputField(
                "sk-ant-…", text: $apiKey, isSecure: true, accessibilityLabel: "API key",
                onSubmit: onSaveKey
            )
            .frame(minWidth: 200, maxWidth: 320)
            .onChange(of: apiKey) { _, _ in onSaveKey() }
        }
        // What is in the box, which is saved as it is typed.
        if apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Callout(
                symbol: "key", tone: .warning, title: "No key yet.",
                detail:
                    "Without one, \(AppInfo.name) uses the free on-device model instead — which is a perfectly good place to stay."
            ) {
                Link(
                    "Create an API key",
                    destination: URL(string: "https://console.anthropic.com/settings/keys")!
                )
                .buttonStyle(QuietButtonStyle())
            }
        }
    }

    /// What applies whichever engine does the work.
    @ViewBuilder
    private var engineOptions: some View {
        SettingsRow("Style", detail: settings.cleanupStyle.detail) {
            Picker("Style", selection: $settings.cleanupStyle) {
                ForEach(CleanupStyle.allCases, id: \.self) { style in
                    Text(style.title).tag(style)
                }
            }
            .modifier(RowPicker(style: .segmented))
        }
        SwitchRow(
            "Use the text around my cursor",
            detail:
                "Reads what's already typed before the cursor so misheard names get fixed from context. Password fields are never read.",
            isOn: $settings.useScreenContext)
        if let cleanup = status.cleanup {
            lastCleanup(cleanup)
        }
        cleanupTest
    }

    /// Cleanup failures are silent by design so they never block a paste —
    /// which makes a broken key, or a switched-off Apple Intelligence, invisible.
    /// This is where it becomes visible.
    private func lastCleanup(_ cleanup: CleanupStatus) -> some View {
        Callout(
            symbol: cleanup.succeeded ? "checkmark.circle" : "exclamationmark.triangle",
            tone: cleanup.succeeded ? .good : .warning,
            title: cleanup.succeeded ? "Last cleanup worked" : "Last cleanup failed",
            detail: cleanup.detail
        ) {
            Text("\(date(cleanup.at)) · \(seconds(cleanup.seconds))")
                .font(Theme.ui(11.5).monospacedDigit())
                .foregroundStyle(Theme.textTertiary)
        }
        .textSelection(.enabled)
    }

    private var cleanupTest: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let testResult {
                VStack(alignment: .leading, spacing: 4) {
                    Text("You said: \"\(Self.testPhrase)\"")
                        .font(Theme.ui(12))
                        .foregroundStyle(Theme.textSecondary)
                    Text(testResult)
                        .font(Theme.ui(13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(isTesting ? "Testing…" : "Test cleanup now", action: onTestCleanup)
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isTesting)
                if isTesting {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: - General

    private var general: some View {
        SettingsSection(
            "General",
            footer:
                "Launch at login is worth leaving on: the speech model takes a few seconds to load, and starting at boot means you never wait for it."
        ) {
            SwitchRow("Show icon in the Dock", isOn: $settings.showInDock)
                .onChange(of: settings.showInDock) { _, _ in onSettingsChanged() }
            SwitchRow(
                "Launch at login",
                isOn: Binding(get: { status.launchAtLogin }, set: { onSetLaunchAtLogin($0) }))
            SwitchRow("Play a sound when recording starts", isOn: $settings.playSounds)
            SettingsRow("Keep history") {
                Picker("Keep history", selection: $settings.retentionDays) {
                    Text("Forever").tag(0)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                }
                .modifier(RowPicker(style: .menu))
            }
            SettingsRow("Clear history (keeps pinned)") {
                Button {
                    isAskingToClear = true
                } label: {
                    Text(ClearHistoryWording.open).foregroundStyle(Theme.danger)
                }
                .buttonStyle(SecondaryButtonStyle())
                // What goes cannot be brought back.
                .confirmationDialog(
                    ClearHistoryWording.title, isPresented: $isAskingToClear,
                    titleVisibility: .visible
                ) {
                    Button(ClearHistoryWording.confirm, role: .destructive, action: onClearHistory)
                    Button(ClearHistoryWording.cancel, role: .cancel) {}
                } message: {
                    Text(ClearHistoryWording.message)
                }
            }
        }
    }

    // MARK: - Wording

    static func fallbackDetail(reason: String) -> String {
        "\(reason) For now, \(AppInfo.name) falls back to basic local cleanup."
    }

    private func seconds(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)).locale(locale)) + "s"
    }

    private func date(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(
                date: .abbreviated, time: .shortened,
                locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }
}

// MARK: - Controls

/// A setting that is on or off.
private struct SwitchRow: View {
    private let title: String
    private let detail: String?
    @Binding private var isOn: Bool

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self._isOn = isOn
    }

    var body: some View {
        SettingsRow(title, detail: detail) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }
}

/// A picker at the end of a row, which already shows its title. It keeps its
/// own width; the row's text wraps instead.
private struct RowPicker<Style: PickerStyle>: ViewModifier {
    let style: Style

    func body(content: Content) -> some View {
        content
            .pickerStyle(style)
            .labelsHidden()
            .fixedSize()
    }
}
