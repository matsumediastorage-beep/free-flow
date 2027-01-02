import AppKit
import SwiftUI

/// Whether the pill is on screen for a state.
enum PillPresence: Equatable {
    case shown
    case hidden
    /// Hidden after a beat, so a quick idle blip between stages doesn't flicker.
    case hiddenAfterPause
}

/// Shows and hides the overlay pill in step with the dictation state.
@MainActor
final class OverlayController {

    private let panel: OverlayPanel
    private let controller: DictationController
    private var hideTask: Task<Void, Never>?
    /// False on a normal launch: loading cached weights is quick and silent, so
    /// the pill stays out of the way. True only on a first-run download.
    private let showsModelLoading: Bool

    /// Read once here rather than per-frame; the panel is AppKit, so it can't
    /// pick this up from the SwiftUI environment the way the pill's contents do.
    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    init(controller: DictationController, showsModelLoading: Bool = true) {
        self.controller = controller
        self.showsModelLoading = showsModelLoading
        self.panel = OverlayPanel {
            OverlayView(controller: controller)
        }

        controller.onStateChange = { [weak self] state in
            self?.apply(state)
        }
    }

    nonisolated static func presence(
        for state: DictationState, showsModelLoading: Bool
    ) -> PillPresence {
        switch state {
        case .idle: return .hiddenAfterPause
        // Minutes, during which the person has to know to wait and not to
        // quit. Worth the pill however the launch began.
        case .preparing(.takingLong): return .shown
        case .preparing where !showsModelLoading: return .hidden
        case .starting, .listening, .transcribing, .polishing, .finished, .failed, .preparing:
            return .shown
        }
    }

    private func apply(_ state: DictationState) {
        hideTask?.cancel()

        switch Self.presence(for: state, showsModelLoading: showsModelLoading) {
        case .hiddenAfterPause:
            hideTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                self?.panel.dismiss()
            }

        case .hidden:
            panel.dismiss()

        case .shown:
            let wasVisible = panel.isVisible
            // Resize to fit the current content before showing.
            panel.contentView?.layoutSubtreeIfNeeded()
            if let fitting = panel.contentView?.fittingSize, fitting.width > 0 {
                // Only animate a resize the user can actually see — an
                // already-hidden panel should just be the right size when it
                // arrives.
                panel.resize(to: fitting, animated: wasVisible && !reduceMotion)
            }
            panel.present()
        }
    }
}
