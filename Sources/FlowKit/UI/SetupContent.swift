import AppKit
import SwiftUI

/// The setup sheet: what macOS still has to be asked for, and a way to each
/// switch. It only draws what it is given; `SetupSheet` does the asking.
struct SetupContent: View {
    private let missing: [Permission]
    private let logo: NSImage?
    private let onOpen: (Permission) -> Void
    private let onCheckAgain: () -> Void
    private let onDone: () -> Void

    /// `logo` is drawn in place of the app's own icon.
    init(
        missing: [Permission], logo: NSImage? = nil, onOpen: @escaping (Permission) -> Void,
        onCheckAgain: @escaping () -> Void, onDone: @escaping () -> Void
    ) {
        self.missing = missing
        self.logo = logo
        self.onOpen = onOpen
        self.onCheckAgain = onCheckAgain
        self.onDone = onDone
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 20)
            ForEach(Permission.allCases, id: \.self) { permission in
                Hairline()
                PermissionRow(permission: permission, isGranted: !missing.contains(permission)) {
                    onOpen(permission)
                }
            }
            Hairline()
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 26)
        .padding(.top, 28)
        .padding(.bottom, 20)
        .frame(width: 500, height: 470)
        .background(Theme.windowBase)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppLogo(size: 40, image: logo)
                .padding(.bottom, 8)
            Text("Two minutes of setup")
                .font(Theme.ui(20, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(
                "macOS makes you grant these yourself. \(AppInfo.name) opens the right page; you flip the switch."
            )
            .font(Theme.ui(13))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("You may need to quit and reopen \(AppInfo.name) after granting.")
                .font(Theme.ui(11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Check again", action: onCheckAgain)
                .buttonStyle(SecondaryButtonStyle())
                .fixedSize()
            Button("Done", action: onDone)
                .buttonStyle(PrimaryButtonStyle())
                .fixedSize()
                .keyboardShortcut(.defaultAction)
        }
    }
}

/// One permission: what it is for, and a way to grant it, or a tick once it is.
private struct PermissionRow: View {
    let permission: Permission
    let isGranted: Bool
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(permission.title)
                    .font(Theme.ui(13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(permission.why)
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if isGranted {
                Image(systemName: "checkmark.circle.fill")
                    .font(Theme.symbol(18))
                    .foregroundStyle(Theme.ready)
                    .accessibilityLabel("Granted")
            } else {
                Button("Open", action: onOpen)
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: 40)
        .animation(.snappy(duration: 0.25), value: isGranted)
    }
}
