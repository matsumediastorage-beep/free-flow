import AppKit
import SwiftUI

/// The system appearance the whole process is in while a view is drawn.
enum ProcessAppearance { case light, dark }

/// Draws a view off screen, the way a window would, and reads the result.
@MainActor
enum ViewRenderer {

    /// Pixels per point in every picture.
    private static let scale = 2

    /// Goes through a real window that is never shown, because nothing simpler
    /// draws the controls that AppKit backs. The window gets no appearance of
    /// its own: a view that should always be dark has to force that itself.
    static func bitmap<V: View>(
        _ view: V, size: CGSize, process: ProcessAppearance = .dark
    ) -> NSBitmapImageRep {
        let app = NSApplication.shared
        let before = app.appearance
        app.appearance = NSAppearance(named: process == .light ? .aqua : .darkAqua)
        defer { app.appearance = before }

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
            backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        // Or the window resizes to what the view would like, not what was asked for.
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // SwiftUI finishes some of its work on the next turns of the run loop.
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        if let layer = host.layer { turnShadowsOver(in: layer) }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    /// A shadow's offset ignores the flip that puts a view's origin at its
    /// top-left when layers are drawn into a picture, though not on screen, so
    /// a shadow meant to fall below would be drawn above. The window is thrown
    /// away afterwards, so nothing is put back.
    private static func turnShadowsOver(in layer: CALayer) {
        if layer.shadowOpacity > 0, layer.contentsAreFlipped() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.shadowOffset.height.negate()
            CATransaction.commit()
        }
        for sublayer in layer.sublayers ?? [] { turnShadowsOver(in: sublayer) }
    }

    /// The colour at a point, counted from the top-left, as 0xRRGGBB. This is
    /// the stored pixel, with no colour-space conversion.
    static func hex(_ rep: NSBitmapImageRep, x: Int, y: Int) -> UInt32 {
        var pixel = [Int](repeating: 0, count: rep.samplesPerPixel)
        rep.getPixel(&pixel, atX: x * scale, y: y * scale)
        return UInt32(pixel[0]) << 16 | UInt32(pixel[1]) << 8 | UInt32(pixel[2])
    }

    /// Whether red, green and blue are each within `tolerance` of each other.
    static func isClose(_ a: UInt32, _ b: UInt32, tolerance: Int = 2) -> Bool {
        [16, 8, 0].allSatisfy { shift in
            abs(Int((a >> shift) & 0xFF) - Int((b >> shift) & 0xFF)) <= tolerance
        }
    }

    /// The share of pixels, 0 to 1, with a channel more than 8 apart. Pictures
    /// of different sizes differ everywhere.
    static func differingFraction(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        let (width, height, samples) = (a.pixelsWide, a.pixelsHigh, a.samplesPerPixel)
        guard b.pixelsWide == width, b.pixelsHigh == height, b.samplesPerPixel == samples,
            let pixelsA = a.bitmapData, let pixelsB = b.bitmapData
        else { return 1 }

        var differing = 0
        for y in 0..<height {
            let rowA = pixelsA + y * a.bytesPerRow
            let rowB = pixelsB + y * b.bytesPerRow
            for x in 0..<width {
                for channel in x * samples..<(x + 1) * samples
                where abs(Int(rowA[channel]) - Int(rowB[channel])) > 8 {
                    differing += 1
                    break
                }
            }
        }
        return Double(differing) / Double(width * height)
    }

    /// Writes the picture, making its folder first if need be.
    static func writePNG(_ rep: NSBitmapImageRep, to url: URL) throws {
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }
}
