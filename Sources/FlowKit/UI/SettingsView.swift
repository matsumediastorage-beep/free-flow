import AppKit
import ServiceManagement
import SwiftUI

/// Feeds `SettingsContent` from the Keychain, the login item, Apple's model and
/// the last cleanup's result, and carries out what it asks for.
struct SettingsView: View {
    @Bindable var settings: Settings
    let history: HistoryStore
    let onSettingsChanged: () -> Void

    @State private var apiKey: String = KeychainStore.apiKey ?? ""
    @State private var lastTestResult: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var cleanupStatus = CleanupStatus.read()
    @State private var isTesting = false

    var body: some View {
        // Handing down `$apiKey` alone would not redraw this view as a key is
        // typed, and `hasAPIKey` would go stale.
        let _ = apiKey
        SettingsContent(
            settings: settings,
            status: SettingsStatus(
                hasAPIKey: KeychainStore.hasAPIKey,
                cleanup: cleanupStatus,
                onDeviceUnavailableReason: AppleFormatter.unavailableReason,
                launchAtLogin: launchAtLogin),
            apiKey: $apiKey,
            testResult: lastTestResult,
            isTesting: isTesting,
            onSaveKey: saveKey,
            onTestCleanup: runCleanupTest,
            onOpenAppleIntelligence: openAppleIntelligence,
            onSetLaunchAtLogin: { enabled in
                launchAtLogin = enabled
                setLaunchAtLogin(enabled)
            },
            onClearHistory: history.clearUnpinned,
            onSettingsChanged: onSettingsChanged)
    }

    // MARK: - Actions

    /// Sends one throwaway request so a broken key surfaces here, on demand,
    /// instead of silently degrading every dictation.
    private func runCleanupTest() {
        let formatter: any TextFormatter
        switch settings.cleanupEngine {
        case .off:
            return
        case .onDevice:
            formatter = AppleFormatter(fallback: PassthroughFormatter())
        case .claude:
            guard let key = KeychainStore.apiKey, !key.isEmpty else { return }
            formatter = ClaudeFormatter(apiKey: key, fallback: PassthroughFormatter())
        }
        isTesting = true
        let context = FormattingContext(
            appName: nil,
            vocabulary: settings.vocabulary,
            precedingText: nil,
            style: settings.cleanupStyle
        )
        Task {
            let result = await formatter.format(Self.testPhrase, context: context)
            lastTestResult = result
            cleanupStatus = CleanupStatus.read()
            isTesting = false
        }
    }

    /// A realistic messy dictation: fillers, a false start, a self-correction,
    /// and a homophone the model has to fix from context.
    static let testPhrase =
        "um so I wanted to to let you know that there meeting is on tuesday no wait thursday at like three thirty"

    private func saveKey() {
        KeychainStore.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        onSettingsChanged()
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Revert the toggle so it reflects reality.
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func openAppleIntelligence() {
        if let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?AppleIntelligence"
        ) {
            NSWorkspace.shared.open(url)
        }
    }
}
