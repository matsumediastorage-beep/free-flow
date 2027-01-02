import AppKit
import SwiftUI

/// The Graphite palette as plain 0xRRGGBB numbers, so a test can work out how
/// readable a pair of colours is. Views use the `Theme` colour of the same name.
enum Palette {

    // MARK: Surfaces

    static let windowBase: UInt32 = 0x0D0E11  // detail area and window background
    static let sidebarBase: UInt32 = 0x111216  // sidebar background
    static let hairline: UInt32 = 0x1F2026  // row dividers, sidebar edge
    static let border: UInt32 = 0x282930  // card edges
    static let controlBorder: UInt32 = 0x30313A  // secondary buttons, key caps
    static let controlFill: UInt32 = 0x0F1013  // secondary button fill
    static let cardTop: UInt32 = 0x1A1B21  // last-dictation card gradient
    static let cardBottom: UInt32 = 0x141519
    static let rowSelected: UInt32 = 0x1D1E25  // selected sidebar row

    // MARK: Text

    static let textPrimary: UInt32 = 0xF2F2F5  // main text; main button fill
    static let textSecondary: UInt32 = 0xA9ABB6  // captions, inactive nav
    static let textTertiary: UInt32 = 0x9799A4  // timestamps, footers, version

    // MARK: Accent and states

    static let accent: UInt32 = 0xAEB8FF  // links, fix highlights, tint
    static let accentBar: UInt32 = 0x8C98FF  // waveform bars
    static let accentBarBright: UInt32 = 0xC9D0FF
    static let ready: UInt32 = 0x3DDC8C  // "Ready" dot, finished checkmark
    static let warning: UInt32 = 0xF5B544  // failure and setup icons
    static let danger: UInt32 = 0xFF6B6B  // delete, on hover

    // MARK: Pill

    static let pillTop: UInt32 = 0x1C1D23  // pill gradient
    static let pillBottom: UInt32 = 0x121317
    static let pillBorder: UInt32 = 0x2C2D35  // pill edge

    /// The pill's light, from the centre out.
    static let orbStops: [UInt32] = [0xF4F7FF, 0xA9B8FF, 0x5A5EF0, 0x23236E]

    // MARK: Contrast

    /// WCAG contrast ratio: 1 for identical colours, 21 for black on white.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// Red, green and blue, each from 0 to 1.
    static func components(_ hex: UInt32) -> (red: Double, green: Double, blue: Double) {
        (
            Double((hex >> 16) & 0xFF) / 255,
            Double((hex >> 8) & 0xFF) / 255,
            Double(hex & 0xFF) / 255
        )
    }

    /// WCAG relative luminance.
    private static func luminance(_ hex: UInt32) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let c = components(hex)
        return 0.2126 * linear(c.red) + 0.7152 * linear(c.green) + 0.0722 * linear(c.blue)
    }
}

/// Free Flow's visual language, in one place.
///
/// Taken from the app icon: a near-black glass tile with violet light coming
/// through it. Violet is the only accent, and it means one thing — "Flow is
/// listening or working". Everything else stays neutral and native so the
/// dashboard still feels like a Mac app rather than a web page in a window.
enum Theme {

    // MARK: Brand colors

    static let violet = Color(red: 0.55, green: 0.36, blue: 0.97)  // #8B5CF6
    static let indigo = Color(red: 0.39, green: 0.40, blue: 0.95)  // #6366F1
    static let orchid = Color(red: 0.75, green: 0.52, blue: 0.99)  // #C084FC
    static let glow = Color(red: 0.85, green: 0.72, blue: 1.00)  // bar highlights

    /// The overlay is always dark, like the icon, whatever the system theme —
    /// it floats over everything, and a dark pill reads on light and dark
    /// windows alike.
    static let pillBase = Color(red: 0.06, green: 0.05, blue: 0.09)

    static let brandGradient = LinearGradient(
        colors: [orchid, violet, indigo],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let barGradient = LinearGradient(
        colors: [glow, orchid, violet],
        startPoint: .top,
        endPoint: .bottom
    )

    // MARK: Type

    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - Graphite

extension Theme {

    // MARK: Surfaces

    static let windowBase = color(Palette.windowBase)
    static let sidebarBase = color(Palette.sidebarBase)
    static let hairline = color(Palette.hairline)
    static let border = color(Palette.border)
    static let controlBorder = color(Palette.controlBorder)
    static let controlFill = color(Palette.controlFill)
    static let cardTop = color(Palette.cardTop)
    static let cardBottom = color(Palette.cardBottom)
    static let rowSelected = color(Palette.rowSelected)

    // MARK: Text

    static let textPrimary = color(Palette.textPrimary)
    static let textSecondary = color(Palette.textSecondary)
    static let textTertiary = color(Palette.textTertiary)

    // MARK: Accent and states

    static let accent = color(Palette.accent)
    static let accentBar = color(Palette.accentBar)
    static let accentBarBright = color(Palette.accentBarBright)
    static let ready = color(Palette.ready)
    static let warning = color(Palette.warning)
    static let danger = color(Palette.danger)

    // MARK: Pill

    static let pillTop = color(Palette.pillTop)
    static let pillBottom = color(Palette.pillBottom)
    static let pillBorder = color(Palette.pillBorder)

    // MARK: Gradients

    static let cardGradient = LinearGradient(
        colors: [cardTop, cardBottom], startPoint: .top, endPoint: .bottom)

    static let pillGradient = LinearGradient(
        colors: [pillTop, pillBottom], startPoint: .top, endPoint: .bottom)

    static let barGradientAccent = LinearGradient(
        colors: [accentBar, accentBarBright], startPoint: .bottom, endPoint: .top)

    /// Sized for the pill's 24-point orb: the last colour lands on its edge.
    static let orbGradient = RadialGradient(
        colors: Palette.orbStops.map(color), center: .center, startRadius: 0, endRadius: 12)

    // MARK: Colour conversion

    static func nsColor(_ hex: UInt32) -> NSColor {
        let c = Palette.components(hex)
        return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
    }

    private static func color(_ hex: UInt32) -> Color {
        let c = Palette.components(hex)
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
    }

    // MARK: Fonts

    /// The only two weights the app uses.
    enum UIWeight { case regular, medium }

    /// Comes with macOS, so nothing is bundled.
    static let uiFamily = "Avenir Next"

    /// The interface font, or the system font at the same size and weight when
    /// the family isn't installed.
    static func uiNSFont(
        _ size: CGFloat, weight: UIWeight = .regular, family: String = uiFamily
    ) -> NSFont {
        let face: String
        let systemWeight: NSFont.Weight
        switch weight {
        case .regular: (face, systemWeight) = ("Regular", .regular)
        case .medium: (face, systemWeight) = ("Medium", .medium)
        }
        let descriptor = NSFontDescriptor(fontAttributes: [.family: family, .face: face])
        return NSFont(descriptor: descriptor, size: size)
            ?? .systemFont(ofSize: size, weight: systemWeight)
    }

    static func ui(_ size: CGFloat, weight: UIWeight = .regular) -> Font {
        Font(uiNSFont(size, weight: weight))
    }

    /// For SF Symbols only; text uses `ui(_:weight:)`.
    static func symbol(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular)
    }

    /// False when the interface is drawing in the system font instead.
    static var uiFontLoaded: Bool {
        uiNSFont(13).familyName == uiFamily
    }
}

/// A rounded, softly-bordered surface for grouping dashboard content.
struct Card<Content: View>: View {
    let padding: CGFloat
    let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    init(padding: CGFloat = 18, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .opacity(colorScheme == .dark ? 0.55 : 0.9)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06), lineWidth: 1)
            }
    }
}

/// Small uppercase label above a card's content.
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
    }
}

/// The brand mark: a miniature of the icon's glowing bars.
struct BrandMark: View {
    var size: CGFloat = 28
    private static let heights: [CGFloat] = [0.3, 0.55, 0.85, 0.55, 0.3]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(Theme.pillBase)
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(Theme.brandGradient, lineWidth: max(1, size * 0.05))
            HStack(spacing: size * 0.06) {
                ForEach(Array(Self.heights.enumerated()), id: \.offset) { _, h in
                    Capsule()
                        .fill(Theme.barGradient)
                        .frame(width: size * 0.08, height: size * 0.6 * h)
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Theme.violet.opacity(0.45), radius: size * 0.18)
        .accessibilityHidden(true)
    }
}
