import SwiftUI

/// The floating pill, following the live dictation. `PillView` does the drawing.
struct OverlayView: View {
    let controller: DictationController

    var body: some View {
        PillView(state: controller.state, level: controller.level, handsFree: controller.isHandsFree)
    }
}
