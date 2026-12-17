import Observation
import SceneSprockets

/// SceneView draws the latest published inputs, then schedules the next main
/// actor step. Keep the link alive through publication AND the following draw.
/// Pausing also requests one coalesced display in MetalSprocketsUI.
@Observable final class FrameDemand: SceneSprockets.ViewDelegate {
    #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
    @ObservationIgnored var frames = 0
    #endif
    private(set) var settled = false
    @ObservationIgnored private var remaining = 2

    func invalidate() {
        remaining = 2
        if settled { settled = false }
    }

    func sceneView(didApplyConstraintsAtTime time: Float) {
        guard remaining > 0 else { return }
        remaining -= 1
        if remaining == 0 { settled = true }
    }
}
