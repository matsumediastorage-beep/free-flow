import SwiftUI

/// What the pill shows at its left end.
enum PillIndicator: Equatable {
    case mic(bright: Bool)
    case checkmark
    case warning
    case nothing
}

/// The floating pill, drawn from plain values. Mirrors `DictationState`.
///
/// Design notes, since this is the one piece of the app you see every time:
///
///  * **Small and dark, always.** A near-black glass capsule with the app
///    icon's microphone lit inside it, and its bars and marks in the icon's
///    purple. Dark reads over any window, light or dark mode, and small means
///    it never covers what you're writing.
///  * **One object changing its mind.** Every state renders into the same
///    capsule and it resizes with a spring, so listening → polishing → done
///    reads as one thing progressing, not a series of popups.
///  * **The microphone means it's working, the waveform says how.** It glows
///    brightest while it listens, and the glow reaches further the louder you
///    are. While you talk the bars follow your voice; while your words are
///    worked on they ripple on their own. You can tell what's happening
///    without reading a word.
///  * **Accessibility.** Reduce Motion drops the ripples and springs; Reduce
///    Transparency makes the capsule solid.
struct PillView: View {
    let state: DictationState
    /// 0...1 mic level, drives the waveform while listening.
    let level: Float
    let handsFree: Bool
    /// Nil follows the Mac's setting, for these two.
    var reduceTransparency: Bool? = nil
    var reduceMotion: Bool? = nil

    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    /// Clear space around the capsule that its shadow is drawn into: the blur
    /// of 40 on every side, moved down by 18. The floating panel is exactly the
    /// size of this view, so without it the shadow would be cut off.
    static let shadowRoom = EdgeInsets(top: 22, leading: 40, bottom: 58, trailing: 40)

    static func indicator(for state: DictationState) -> PillIndicator {
        switch state {
        case .listening: return .mic(bright: true)
        case .starting, .transcribing, .polishing, .preparing: return .mic(bright: false)
        case .finished: return .checkmark
        case .failed: return .warning
        case .idle: return .nothing
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            indicator
            content
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        // The microphone's height plus the padding, so states without it match.
        .frame(minHeight: 40)
        .background { capsule }
        .padding(Self.shadowRoom)
        // Dark whatever the Mac is set to: the material behind the capsule
        // follows the colour scheme.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .animation(transition, value: state)
    }

    private var isSolid: Bool { reduceTransparency ?? systemReduceTransparency }
    private var isStill: Bool { reduceMotion ?? systemReduceMotion }

    private var transition: Animation {
        isStill ? .easeOut(duration: 0.12) : .snappy(duration: 0.28, extraBounce: 0.06)
    }

    // MARK: - The capsule

    private var capsule: some View {
        ZStack {
            Capsule(style: .circular)
                .fill(.ultraThinMaterial)
                .opacity(isSolid ? 0 : 1)
            Capsule(style: .circular)
                .fill(Theme.pillGradient)
                .opacity(isSolid ? 1 : 0.82)
            // Light catching the top, just inside the edge and following its curve.
            Capsule(style: .circular)
                .inset(by: 1)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.08), .clear], startPoint: .top, endPoint: .center),
                    lineWidth: 1)
            Capsule(style: .circular)
                .strokeBorder(Theme.pillBorder, lineWidth: 1)
        }
        .compositingGroup()
        // A radius is half of a blur of 40.
        .shadow(color: .black.opacity(0.55), radius: 20, y: 18)
    }

    // MARK: - Per-state content

    @ViewBuilder
    private var indicator: some View {
        switch Self.indicator(for: state) {
        case .mic(let bright):
            // Held still, the glow sits where an ordinary speaking voice puts it.
            MicGlyph(bright: bright, reach: isStill ? 0.5 : CGFloat(max(0, min(1, level))))
                .animation(isStill ? nil : .easeOut(duration: 0.14), value: level)
        case .checkmark:
            Image(systemName: "checkmark.circle.fill")
                .font(Theme.symbol(14))
                .foregroundStyle(Theme.ready)
                .contentTransition(.symbolEffect(.replace))
        case .warning:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(Theme.symbol(13))
                .foregroundStyle(Theme.warning)
        case .nothing:
            EmptyView()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .listening:
            LiveWaveform(level: level, reduceMotion: isStill)
            if handsFree {
                caption("Hands-free")
            }

        case .starting:
            WorkingWaveform(reduceMotion: isStill, quiet: true)

        case .transcribing:
            WorkingWaveform(reduceMotion: isStill)
            caption("Transcribing")

        case .polishing:
            WorkingWaveform(reduceMotion: isStill)
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(Theme.symbol(11))
                    .foregroundStyle(Theme.pillAccent)
                    .symbolEffect(.pulse, isActive: !isStill)
                caption("Polishing")
            }

        case .finished(let text):
            message(text.onOneLine)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 320, alignment: .leading)
                .transition(.opacity)

        case .failed(let text):
            WrappingWidth(limit: 300) {
                message(text).lineLimit(2)
            }

        case .preparing(.loading(let fraction)):
            PillProgress(fraction: fraction)
            caption("Downloading speech model · \(Int(fraction * 100))%")

        case .preparing(.warming):
            WorkingWaveform(reduceMotion: isStill, quiet: true)
            caption("Getting ready")

        case .preparing(.takingLong):
            WorkingWaveform(reduceMotion: isStill, quiet: true)
            WrappingWidth(limit: 300) {
                message(SetupCopy.pill).lineLimit(2)
            }

        case .idle:
            EmptyView()
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(Theme.ui(13, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
    }

    private func caption(_ text: String) -> some View {
        message(text)
            .fixedSize()
            .transition(.opacity)
    }
}

/// As wide as its text on one line, up to `limit`, and as tall as the text is
/// at that width.
///
/// The floating panel asks the pill for its ideal size. Under a plain
/// `frame(maxWidth:)` that is one line tall however long the text, so a second
/// line would have no room.
private struct WrappingWidth: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let width = min(text.sizeThatFits(.unspecified).width, limit)
        let height = text.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

// MARK: - Progress

/// How much of the speech model has arrived.
///
/// Drawn by hand: the system's progress bar came out grey in the pill's
/// pictures whatever tint it was given.
private struct PillProgress: View {
    let fraction: Double

    private static let width: CGFloat = 90

    var body: some View {
        Capsule()
            .fill(Theme.textPrimary.opacity(0.14))
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(Theme.pillAccent)
                    // Never narrower than it is tall, so 0% is a dot, not a sliver.
                    .frame(width: max(4, Self.width * CGFloat(max(0, min(1, fraction)))))
            }
            .frame(width: Self.width, height: 4)
            // The caption beside it says the same in words.
            .accessibilityHidden(true)
    }
}

// MARK: - The microphone

/// The app icon's microphone, drawn as plain shapes so it stays sharp at the
/// pill's size: a capsule, the cradle under it, and a short stem.
struct MicGlyph: View {
    /// Fully lit while it listens, dimmer while it works.
    let bright: Bool
    /// 0...1: how far the glow reaches while lit.
    var reach: CGFloat = 0.5

    static let size: CGFloat = 20

    var body: some View {
        ZStack {
            MicBody().fill(Theme.pillMic)
            MicCradle().stroke(
                Theme.pillAccent,
                style: StrokeStyle(lineWidth: Self.size * 1.9 / 24, lineCap: .round))
        }
        .frame(width: Self.size, height: Self.size)
        .opacity(bright ? 1 : 0.7)
        // A close light and a wide one, which is what reads as a glow.
        .shadow(color: Theme.pillGlow.opacity(bright ? 0.95 : 0.5), radius: 2.5)
        .shadow(color: Theme.pillGlow.opacity(bright ? 0.6 : 0), radius: 5 + 4 * reach)
        .accessibilityHidden(true)
    }
}

// Both are laid out on the icon's 24-unit grid.

private struct MicBody: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 24
        return Path(
            roundedRect: CGRect(
                x: rect.minX + 9 * unit, y: rect.minY + 2.5 * unit,
                width: 6 * unit, height: 11.5 * unit),
            cornerRadius: 3 * unit)
    }
}

private struct MicCradle: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 24
        var path = Path()
        // The lower half of a circle round the capsule.
        path.addArc(
            center: CGPoint(x: rect.minX + 12 * unit, y: rect.minY + 11 * unit),
            radius: 6.5 * unit, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.move(to: CGPoint(x: rect.minX + 12 * unit, y: rect.minY + 17.5 * unit))
        path.addLine(to: CGPoint(x: rect.minX + 12 * unit, y: rect.minY + 21 * unit))
        return path
    }
}

// MARK: - Waveforms

private enum Bars {
    static let count = 7
    static let width: CGFloat = 3
    static let corner: CGFloat = 2
    static let spacing: CGFloat = 3
    static let maxHeight: CGFloat = 20
    static let minHeight: CGFloat = 3

    /// Taller in the middle, so even silence has a shape.
    static func envelope(_ index: Int) -> CGFloat {
        let center = CGFloat(count - 1) / 2
        let distance = abs(CGFloat(index) - center) / center
        return 1 - distance * 0.55
    }
}

/// Bars that follow your voice.
///
/// Growing out from the centre line, and shaped by a fixed envelope, is what
/// makes it read as a voice instead of a bar chart. Each bar gets a slightly
/// different share of the level so it looks alive rather than like one bar
/// copied seven times.
struct LiveWaveform: View {
    let level: Float
    var reduceMotion: Bool = false

    @State private var smoothed: [CGFloat] = Array(repeating: 0, count: Bars.count)

    var body: some View {
        HStack(alignment: .center, spacing: Bars.spacing) {
            ForEach(0..<Bars.count, id: \.self) { index in
                RoundedRectangle(cornerRadius: Bars.corner, style: .continuous)
                    .fill(Theme.pillAccent)
                    .frame(
                        width: Bars.width,
                        height: max(
                            Bars.minHeight,
                            smoothed[index] * Bars.maxHeight * Bars.envelope(index)))
            }
        }
        .frame(height: Bars.maxHeight)
        .animation(reduceMotion ? nil : .spring(response: 0.16, dampingFraction: 0.72), value: smoothed)
        .onChange(of: level, initial: true) { _, newValue in
            // Square root so quiet speech still visibly moves the bars.
            let target = CGFloat(sqrt(max(0, min(1, newValue))))
            smoothed = smoothed.indices.map { index in
                let jitter = 0.7 + 0.3 * CGFloat((index * 7 + Int(target * 40)) % 5) / 4
                return max(0.12, target * jitter)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Bars that ripple on their own while your words are worked on.
struct WorkingWaveform: View {
    var reduceMotion: Bool = false
    /// Smaller amplitude, for "starting" and "getting ready".
    var quiet: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            // Held still, it is always the same moment of the ripple.
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: Bars.spacing) {
                ForEach(0..<Bars.count, id: \.self) { index in
                    let phase = t * 5.5 - Double(index) * 0.45
                    let wave = (sin(phase) + 1) / 2
                    let amplitude: CGFloat = quiet ? 0.35 : 0.65
                    let height = reduceMotion
                        ? 0.3 : 0.15 + CGFloat(wave) * amplitude
                    RoundedRectangle(cornerRadius: Bars.corner, style: .continuous)
                        .fill(Theme.pillAccent)
                        .opacity(0.55 + 0.45 * wave)
                        .frame(
                            width: Bars.width,
                            height: max(Bars.minHeight, height * Bars.maxHeight * Bars.envelope(index)))
                }
            }
            .frame(height: Bars.maxHeight)
        }
        .accessibilityHidden(true)
    }
}
