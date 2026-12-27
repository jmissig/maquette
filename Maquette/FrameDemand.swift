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
    @ObservationIgnored private var pendingPreview: (() -> Void)?

    // One pending update, not a task per slider event. ScenePresenter calls
    // updateAtTime on the main actor before taking its next graph snapshot.
    func previewOnNextFrame(_ apply: @escaping () -> Void) {
        pendingPreview = apply
        invalidate()
    }

    func flushPreview() {
        let apply = pendingPreview
        pendingPreview = nil
        apply?()
    }

    @ObservationIgnored var advanceCamera: ((Float) -> Bool)?
    @ObservationIgnored var advanceCut: ((Float) -> Bool)?

    func sceneView(updateAtTime time: Float, deltaTime: Float) {
        flushPreview()
        if let step = advanceCamera {
            if !step(deltaTime) { advanceCamera = nil }
            invalidate()
        }
        if let step = advanceCut {
            if !step(deltaTime) { advanceCut = nil }
            invalidate()
        }
    }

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
