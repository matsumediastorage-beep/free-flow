import Foundation

@testable import FlowKit

// Top-level code is @MainActor under Swift 6, which is what the UI-facing types
// under test require.
let suite = TestSuite()

print("Hotkey state machine")
await registerHotkeyTests(suite)

print("\nDictation lifecycle")
await registerDictationTests(suite)

print("\nText formatting")
await registerFormattingTests(suite)

print("\nHistory")
await registerHistoryTests(suite)

print("\nPasting")
await registerTextInserterTests(suite)

print("\nLook")
await registerThemeTests(suite)

print("\nHome")
await registerHomeModelTests(suite)

print("\nCopy and paste")
await registerEntryActionsTests(suite)

print("\nHistory screen")
await registerHistoryGroupingTests(suite)

print("\nWords")
await registerWordsTests(suite)

print("\nPill")
await registerPillTests(suite)

print("\nMenu bar")
await registerMenuModelTests(suite)

print("\nOne copy at a time")
await registerSingleInstanceTests(suite)

print("\nRename note")
await registerRenameNoteTests(suite)

print("\nWindow")
await registerWindowTests(suite)

print("\nSource rules")
await registerSourceRulesTests(suite)

if !skipRendering {
    print("\nPictures")
    await registerPreviewTests(suite)
}

if !CommandLine.arguments.contains("--skip-permissions") {
    print("\nPermissions")
    print("  (macOS may show a microphone prompt — that is the point of the first test)")
    await registerPermissionsTests(suite)
}

exit(suite.summarize())
