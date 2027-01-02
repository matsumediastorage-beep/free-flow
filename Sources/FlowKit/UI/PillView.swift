import SwiftUI

/// What the pill shows at its left end.
enum PillIndicator: Equatable {
    case orb(bright: Bool)
    case checkmark
    case warning
    case nothing
}

/// The floating pill, drawn from plain values. Mirrors `DictationState`.
///
/// Design notes, since this is the one piece of the app you see every time:
///
///  * **Small and dark, always.** A near-black glass capsule with a light in
///    it. Dark reads over any window, light or dark mode, and small means it
///    never covers what you're writing.
///  * **One object changing its mind.** Every state renders into the same
///    capsule and it resizes with a spring, so listening → polishing → done
///    reads as one thing progressing, not a series of popups.
///  * **The light means it's working, the waveform says how.** The orb is
///    brightest while it listens. While you talk the bars follow your voice;
///    while your words are worked on they ripple on their own. You can tell
///    what's happening without reading a word.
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
        case .listening: return .orb(bright: true)
        case .starting, .transcribing, .polishing, .preparing: return .orb(bright: false)
        case .finished: return .checkmark
        case .failed: return .warning
        case .idle: return .nothing
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            indicator
            content
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        // The orb's height plus the padding, so states without it match.
        .frame(minHeight: 44)
        .background { capsule }
        .padding(Self.shadowRoom)
        // The window's preference alone leaves the progress bar's track light
        // on a Light Mac.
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
        case .orb(let bright):
            Circle()
                .fill(Theme.orbGradient)
                .frame(width: 24, height: 24)
                .opacity(bright ? 1 : 0.75)
                .shadow(color: Theme.accent.opacity(bright ? 0.55 : 0), radius: 7)
                .accessibilityHidden(true)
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
                    .foregroundStyle(Theme.accent)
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
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .tint(Theme.accent)
                .frame(width: 90)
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

// MARK: - Waveforms

private enum Bars {
    static let count = 13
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
/// copied thirteen times.
struct LiveWaveform: View {
    let level: Float
    var reduceMotion: Bool = false

    @State private var smoothed: [CGFloat] = Array(repeating: 0, count: Bars.count)

    var body: some View {
        HStack(alignment: .center, spacing: Bars.spacing) {
            ForEach(0..<Bars.count, id: \.self) { index in
                RoundedRectangle(cornerRadius: Bars.corner, style: .continuous)
                    .fill(Theme.barGradientAccent)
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
                        .fill(Theme.barGradientAccent)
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
