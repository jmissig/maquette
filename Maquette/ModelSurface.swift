import MetalSprocketsUI
import simd
import SceneSprockets
import SceneSprocketsPBR
import SwiftUI

struct ModelSurface: View {
    @Bindable var scene: BuildingScene
    let session: ModelSession
    let showDebug: Bool
    @State private var gyro = GyroLook()
    @Environment(\.scenePhase) private var phase
    @State private var meter = FrameMeter()

    private struct Inputs: Equatable {
        let revision: UInt64
        let size: CGSize
        let camera: simd_float4x4
        let zoom: Float
        let mode: CameraMode
        let phase: ScenePhase
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                let compact = proxy.size.width < 600
                let inputs = Inputs(revision: scene.revision, size: proxy.size,
                                    camera: scene.framing.viewMatrix(in: proxy.size, look: gyro.rotation),
                                    zoom: scene.framing.zoom, mode: scene.framing.mode, phase: phase)
                let lighting = scene.lightingFrame
                SceneView(scene.graph, pointOfView: scene.camera, renderers: lighting.renderers)
                    .sceneCamera(matrix: .constant(inputs.camera),
                                 override: scene.projection(for: scene.framing, in: proxy.size))
                    .sceneDelegate(scene.demand)
                    .sceneShadows(lighting.shadows)
                    .sceneAntialiasing(sampleCount: scene.sampleCount)
                    .onSceneFrameTimingChange(id: showDebug) { timing in
                        #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
                        scene.demand.frames += 1
                        #endif
                        if showDebug { meter.sample(fps: timing.currentFPS, gpuTime: timing.gpuTime, graph: scene.graph) }
                    }
                    .metalIsPaused(phase != .active || (!scene.moving && scene.demand.settled))
                    .onChange(of: inputs, initial: true) { scene.demand.invalidate() }
                    .onChange(of: scene.framing.matrix) { scene.cameraMoved() }
                    .onChange(of: scene.framing.zoom) { scene.cameraMoved() }
                    .overlay { CameraInput(camera: $scene.framing, gyro: gyro) }
                    .task(id: scene.framing.mode == .gyro && phase == .active) {
                        if scene.framing.mode == .gyro && phase == .active { await gyro.track() }
                    }
                    .onChange(of: gyro.rotation) { scene.cameraMoved() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Architectural model")
                    .accessibilityHint("Use the camera controls to turn, pan or zoom.")
                    .overlay(alignment: .topLeading) {
                        if showDebug { PerformanceOverlay(meter: meter, session: session) }
                    }
                    .overlay(alignment: .bottom) {
                        GlassEffectContainer(spacing: 8) {
                            HStack(alignment: .bottom, spacing: 8) {
                                ViewerModes(mode: $scene.framing.mode, gyroAvailable: gyro.available)
                                    .layoutPriority(1)
                                Spacer(minLength: 0)
                                if let current = scene.selectedFloor, scene.floors.count > 1 {
                                    FloorSelector(floors: scene.floors, selected: Binding(
                                        get: { session.displayedFloor ?? current },
                                        set: { session.selectFloor($0) }
                                    ))
                                    .frame(maxWidth: 130, alignment: .trailing)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 12)
                        }
                    }
                    .toolbar {
                        ToolbarItemGroup {
                            Menu("Camera Controls", systemImage: "rotate.3d") {
                                if compact {
                                    Section {
                                        zoomIn
                                        zoomOut
                                    }
                                }
                                if !scene.framing.mode.flat {
                                    Section("Orbit") {
                                        Button("Turn Left") { scene.framing.orbit(yawBy: .pi / 8, tiltBy: 0) }
                                        Button("Turn Right") { scene.framing.orbit(yawBy: -.pi / 8, tiltBy: 0) }
                                        Button("Raise Camera") { scene.framing.orbit(yawBy: 0, tiltBy: .pi / 12) }
                                        Button("Lower Camera") { scene.framing.orbit(yawBy: 0, tiltBy: -.pi / 12) }
                                    }
                                }
                                Section("Move Model") {
                                    Button("Left") { move(-1, 0, in: proxy.size) }
                                    Button("Right") { move(1, 0, in: proxy.size) }
                                    Button("Up") { move(0, -1, in: proxy.size) }
                                    Button("Down") { move(0, 1, in: proxy.size) }
                                }
                            }
                            #if os(iOS)
                            .menuActionDismissBehavior(.disabled)
                            #endif
                            if !compact { zoomOut }
                            Button("Reset Framing", systemImage: "viewfinder") { scene.framing = scene.initialCamera }
                                .disabled(scene.framing.isAtOpening && scene.framing.mode == .iso)
                                .keyboardShortcut("0")
                            if !compact { zoomIn }
                        }
                    }
            }
        }
        .task(id: session.floorRequest) { [request = session.floorRequest] in
            if let request { await session.fulfillFloorRequest(request) }
        }
    }

    private var zoomOut: some View {
        Button("Zoom Out", systemImage: "minus.magnifyingglass") { scene.framing.magnify(1 / 1.5) }
            .disabled(scene.framing.zoom <= scene.framing.zoomRange.lowerBound)
            .keyboardShortcut("-")
    }

    private var zoomIn: some View {
        Button("Zoom In", systemImage: "plus.magnifyingglass") { scene.framing.magnify(1.5) }
            .disabled(scene.framing.zoom >= scene.framing.zoomRange.upperBound)
            .keyboardShortcut("=")
    }

    private func move(_ x: CGFloat, _ y: CGFloat, in size: CGSize) {
        scene.framing.reframe(from: .zero, to: CGPoint(x: size.width * x / 8, y: size.height * y / 8),
                               factor: 1, in: size)
    }
}
