import MetalSprocketsUI
import simd
import SceneSprockets
import SceneSprocketsPBR
import SwiftUI

struct ModelSurface: View {
    @Bindable var scene: BuildingScene
    let session: ModelSession
    let showDebug: Bool
    private var controlsHidden: Bool { session.controlsHidden }
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var gyro = GyroLook()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var phase
    @State private var meter = FrameMeter()
    @FocusState private var cameraFocused: Bool
    @Environment(\.appearsActive) private var windowActive

    private struct Inputs: Equatable {
        let revision: UInt64
        let size: CGSize
        let camera: simd_float4x4
        let zoom, verticalFOV: Float
        let mode: CameraMode
        let phase: ScenePhase
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                let inputs = Inputs(revision: scene.revision, size: proxy.size,
                                    camera: scene.framing.viewMatrix(in: proxy.size, look: gyro.rotation),
                                    zoom: scene.framing.zoom, verticalFOV: scene.framing.verticalFOV, mode: scene.framing.mode, phase: phase)
                let lighting = scene.lightingFrame
                SceneView(scene.graph, pointOfView: scene.camera, renderers: lighting.renderers)
                    .sceneCamera(matrix: .constant(inputs.camera),
                                 override: scene.projection(for: scene.framing, in: proxy.size))
                    .sceneDelegate(scene.demand)
                    .sceneShadows(lighting.shadows)
                    .sceneAntialiasing(sampleCount: scene.sampleCount)
                    .onSceneFrameTimingChange(id: showDebug) { timing in
                        session.firstFrame()
                        #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
                        scene.demand.frames += 1
                        #endif
                        if showDebug { meter.sample(fps: timing.currentFPS, gpuTime: timing.gpuTime, graph: scene.graph) }
                    }
                    // Both shading paths output linear RGB, just like the offscreen renderer.
                    .metalColorPixelFormat(.bgra8Unorm_srgb)
                    .metalIsPaused(phase != .active || (!scene.moving && scene.demand.settled))
                    .onChange(of: colorScheme, initial: true) { scene.setBackdrop(dark: colorScheme == .dark) }
                    .onChange(of: inputs.size, initial: true) { scene.cutawayViewport = inputs.size }
                    .onChange(of: inputs, initial: true) { scene.demand.invalidate() }
                    .onChange(of: scene.framing.matrix) { scene.cameraMoved() }
                    .onChange(of: scene.framing.zoom) { scene.cameraMoved() }
                    .overlay {
                        CameraInput(camera: manualCamera, gyro: gyro, begin: {
                            let flying = scene.demand.advanceCamera != nil
                            session.stopFlight()
                            return !flying
                        }, tap: { point in
                            if !controlsHidden, scene.activate(at: point, in: inputs.size, camera: inputs.camera) { return }
                            #if os(iOS)
                            session.controlsHidden.toggle()
                            #endif
                        })
                    }
                    .task(id: scene.framing.mode == .gyro && phase == .active) {
                        if scene.framing.mode == .gyro && phase == .active { await gyro.track() }
                    }
                    .onChange(of: gyro.rotation) { scene.cameraMoved() }
                    .onChange(of: phase) {
                        if phase != .active {
                            session.stopFlight()
                            session.stopWalking()
                            scene.editTime(false)
                        }
                    }
                    .onChange(of: reduceMotion) {
                        if reduceMotion { session.stopFlight() }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Architectural model")
                    .accessibilityHint(scene.framing.looksInPlace
                        ? Text("Use the camera controls to look around or zoom.")
                        : Text("Use the camera controls to turn, pan or zoom."))
                    #if os(iOS)
                    .accessibilityAction(named: controlsHidden ? Text("Show Controls") : Text("Hide Controls")) {
                        session.controlsHidden.toggle()
                    }
                    #endif
                    .toolbar {
                        ToolbarItemGroup {
                            LightingControls(sunlight: Binding(
                                get: { scene.sunlight },
                                set: { scene.setSunlight($0) }
                            ), editTime: scene.editTime, registered: scene.solar != nil, error: scene.lightingError)
                            Menu("Camera Controls", systemImage: "rotate.3d") {
                                Section {
                                    zoomIn(in: proxy.size)
                                    zoomOut(in: proxy.size)
                                }
                                if scene.framing.mode == .iso {
                                    Section("Turn Model") {
                                        Button("Counterclockwise") { manualCamera.wrappedValue.turnModel(clockwise: -.pi / 12) }
                                        Button("Clockwise") { manualCamera.wrappedValue.turnModel(clockwise: .pi / 12) }
                                    }
                                } else if scene.framing.looksInPlace {
                                    Section("Look Around") {
                                        Button("Look Left") { manualCamera.wrappedValue.orbit(yawBy: .pi / 8, tiltBy: 0) }
                                        Button("Look Right") { manualCamera.wrappedValue.orbit(yawBy: -.pi / 8, tiltBy: 0) }
                                        Button("Look Up") { manualCamera.wrappedValue.orbit(yawBy: 0, tiltBy: -.pi / 12) }
                                        Button("Look Down") { manualCamera.wrappedValue.orbit(yawBy: 0, tiltBy: .pi / 12) }
                                    }
                                } else if scene.framing.mode.hasDepth {
                                    Section("Orbit") {
                                        Button("Turn Left") { manualCamera.wrappedValue.orbit(yawBy: .pi / 8, tiltBy: 0) }
                                        Button("Turn Right") { manualCamera.wrappedValue.orbit(yawBy: -.pi / 8, tiltBy: 0) }
                                        Button("Raise Camera") { manualCamera.wrappedValue.orbit(yawBy: 0, tiltBy: .pi / 12) }
                                        Button("Lower Camera") { manualCamera.wrappedValue.orbit(yawBy: 0, tiltBy: -.pi / 12) }
                                    }
                                }
                                if !scene.framing.looksInPlace {
                                    Section("Move Model") {
                                        Button("Left") { move(-1, 0, in: proxy.size) }
                                        Button("Right") { move(1, 0, in: proxy.size) }
                                        Button("Up") { move(0, -1, in: proxy.size) }
                                        Button("Down") { move(0, 1, in: proxy.size) }
                                    }
                                }
                            }
                            #if os(iOS)
                            .menuActionDismissBehavior(.disabled)
                            #endif
                            Button("Reset Framing", systemImage: "viewfinder") { session.resetFraming() }
                                .disabled(scene.framing.isAtOpening)
                                .keyboardShortcut("0")
                        }
                    }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($cameraFocused)
        .onChange(of: scene.framing.mode, initial: true) {
            if scene.framing.mode == .perspective { cameraFocused = true }
        }
        .onChange(of: cameraFocused) { if !cameraFocused { session.stopWalking() } }
        .onChange(of: windowActive) { if !windowActive { session.stopWalking() } }
        .onDisappear { session.stopWalking() }
        .onKeyPress(phases: .all) { press in
            let key = press.key.character.lowercased()
            guard scene.framing.mode == .perspective, key.count == 1, let letter = key.first,
                  "wasdqe".contains(letter) else { return .ignored }
            // Always accept releases, even if a modifier changed while the key was down.
            if press.phase != .up, !press.modifiers.isDisjoint(with: [.command, .control, .option]) {
                return .ignored
            }
            if press.phase != .repeat { session.movementKey(letter, down: press.phase == .down) }
            return .handled
        }
        #if os(iOS)
        // Measure the camera and gesture surface in the same full-size canvas.
        // The overlays below still follow the system safe areas.
        .ignoresSafeArea(.container)
        .toolbarVisibility(controlsHidden ? .hidden : .automatic, for: .navigationBar, .bottomBar)
        .statusBarHidden(controlsHidden)
        .persistentSystemOverlays(controlsHidden ? .hidden : .automatic)
        #endif
        .overlay(alignment: .topLeading) {
            if showDebug && !controlsHidden { PerformanceOverlay(meter: meter, session: session) }
        }
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .bottomBar) { floorSelector }
                .sharedBackgroundVisibility(floorUsesMenu ? .automatic : .hidden)
            if let location = session.location {
                ToolbarItem(placement: .bottomBar) { locationMenu(location) }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                ViewerModes(mode: cameraMode, gyroAvailable: gyro.available)
            }
            .sharedBackgroundVisibility(.hidden)
            if scene.framing.mode.flat {
                ToolbarItem(placement: .bottomBar) {
                    ElevationPicker(mode: cameraMode)
                }
            }
        }
        #else
        .toolbar {
            ToolbarItemGroup {
                floorSelector
                if let location = session.location { locationMenu(location) }
                ViewerModes(mode: cameraMode, gyroAvailable: gyro.available)
                ElevationPicker(mode: cameraMode)
            }
        }
        #endif
        .alert("Couldn’t Change Layout", isPresented: Binding(
            get: { scene.choiceError != nil }, set: { if !$0 { scene.choiceError = nil } }
        )) {} message: { Text(scene.choiceError ?? "") }
        .task(id: session.floorRequest) { [request = session.floorRequest] in
            if let request { await session.fulfillFloorRequest(request) }
        }
    }

    private var manualCamera: Binding<OrbitCamera> {
        Binding(get: { scene.framing }, set: {
            session.stopFlight()
            scene.framing = $0
        })
    }

    private var cameraMode: Binding<CameraMode> {
        Binding(get: { scene.framing.mode }, set: { session.changeMode($0) })
    }

    private func locationMenu(_ current: Building.Location) -> some View {
        Menu {
            ForEach(session.locations) { location in
                Button {
                    session.selectLocation(location, reduceMotion: reduceMotion)
                } label: {
                    if location.id == current.id {
                        Label(location.label, systemImage: "checkmark")
                    } else {
                        Text(location.label)
                    }
                }
            }
        } label: {
            #if os(iOS)
            if sizeClass == .compact {
                Image(systemName: "chevron.down.circle").accessibilityLabel(Text(current.label))
            } else {
                Text(current.label).lineLimit(1).truncationMode(.tail)
            }
            #else
            Text(current.label).lineLimit(1).truncationMode(.tail)
            #endif
        }
        .accessibilityHint("Choose a saved camera location.")
    }

    @ViewBuilder private var floorSelector: some View {
        if let current = scene.selectedFloor, scene.floors.count > 1 || !session.locations.isEmpty {
            FloorSelector(floors: scene.floors, selected: Binding(
                get: { session.location == nil ? .floor(session.displayedFloor ?? current) : .locations },
                set: { choice in
                    switch choice {
                    case .floor(let floor): session.selectFloor(floor)
                    case .locations: session.enterLocations()
                    }
                }
            ), hasLocations: !session.locations.isEmpty, usesMenu: floorUsesMenu)
        }
    }

    private var floorUsesMenu: Bool {
        #if os(iOS)
        if sizeClass == .compact { return true }
        #endif
        return scene.floors.count + (session.locations.isEmpty ? 0 : 1) > 5
    }

    private func zoomOut(in size: CGSize) -> some View {
        Button("Zoom Out", systemImage: "minus.magnifyingglass") { manualCamera.wrappedValue.magnify(1 / 1.5, in: size) }
            .disabled(scene.framing.zoom <= scene.framing.zoomRange(in: size).lowerBound)
            .keyboardShortcut("-")
    }

    private func zoomIn(in size: CGSize) -> some View {
        Button("Zoom In", systemImage: "plus.magnifyingglass") { manualCamera.wrappedValue.magnify(1.5, in: size) }
            .disabled(scene.framing.zoom >= scene.framing.zoomRange(in: size).upperBound)
            .keyboardShortcut("=")
    }

    private func move(_ x: CGFloat, _ y: CGFloat, in size: CGSize) {
        manualCamera.wrappedValue.reframe(from: .zero, to: CGPoint(x: size.width * x / 8, y: size.height * y / 8),
                               factor: 1, in: size)
    }
}
