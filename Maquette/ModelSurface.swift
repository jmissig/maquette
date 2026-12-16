import SceneSprockets
import SceneSprocketsPBR
import SwiftUI

struct ModelSurface: View {
    let scene: BuildingScene
    @State private var camera: OrbitCamera

    init(scene: BuildingScene) {
        self.scene = scene
        _camera = State(initialValue: scene.initialCamera)
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                SceneView(scene.graph, pointOfView: scene.camera, renderers: [scene.renderer])
                    .sceneCamera(matrix: .constant(camera.matrix),
                                 override: .orthographic(halfHeight: camera.halfHeight(in: proxy.size)))
                    .sceneShadows(scene.shadows)
                    .sceneAntialiasing(sampleCount: scene.sampleCount)
                    .overlay { CameraInput(camera: $camera) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Architectural model")
                    .accessibilityHint("Use the camera controls to turn, pan or zoom.")
                    .toolbar {
                        ToolbarItemGroup {
                            Menu("Camera Controls", systemImage: "rotate.3d") {
                                Section("Orbit") {
                                    Button("Turn Left") { camera.orbit(yawBy: .pi / 8, tiltBy: 0) }
                                    Button("Turn Right") { camera.orbit(yawBy: -.pi / 8, tiltBy: 0) }
                                    Button("Raise Camera") { camera.orbit(yawBy: 0, tiltBy: .pi / 12) }
                                    Button("Lower Camera") { camera.orbit(yawBy: 0, tiltBy: -.pi / 12) }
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
                            Button("Zoom Out", systemImage: "minus.magnifyingglass") { camera.magnify(1 / 1.5) }
                                .disabled(camera.zoom <= OrbitCamera.zoomRange.lowerBound)
                                .keyboardShortcut("-")
                            Button("Reset Framing", systemImage: "viewfinder") { camera = scene.initialCamera }
                                .disabled(camera.isAtOpening)
                                .keyboardShortcut("0")
                            Button("Zoom In", systemImage: "plus.magnifyingglass") { camera.magnify(1.5) }
                                .disabled(camera.zoom >= OrbitCamera.zoomRange.upperBound)
                                .keyboardShortcut("=")
                        }
                    }
            }
        }
    }

    private func move(_ x: CGFloat, _ y: CGFloat, in size: CGSize) {
        camera.reframe(from: .zero, to: CGPoint(x: size.width * x / 8, y: size.height * y / 8),
                       factor: 1, in: size)
    }
}
