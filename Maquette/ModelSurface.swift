import SceneSprockets
import SceneSprocketsPBR
import SwiftUI

struct ModelSurface: View {
    let scene: BuildingScene

    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    private func limited(_ value: CGFloat) -> CGFloat {
        min(8, max(0.5, value))
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                let aspect = Float(proxy.size.width / proxy.size.height)
                SceneView(scene.graph, pointOfView: scene.camera, renderers: [scene.renderer])
                    .sceneCamera(override: scene.projection(aspect: aspect, zoom: Float(limited(zoom * pinch))))
                    .sceneShadows(scene.shadows)
                    .sceneAntialiasing(sampleCount: scene.sampleCount)
            }
        }
        .contentShape(Rectangle())
        .gesture(MagnifyGesture()
            .updating($pinch) { value, scale, _ in scale = value.magnification }
            .onEnded { zoom = limited(zoom * $0.magnification) })
        .toolbar {
            ToolbarItemGroup {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { zoom = limited(zoom / 1.5) }
                    .disabled(zoom <= 0.5)
                    .keyboardShortcut("-")
                Button("Reset Framing", systemImage: "viewfinder") { zoom = 1 }
                    .disabled(zoom == 1)
                    .keyboardShortcut("0")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { zoom = limited(zoom * 1.5) }
                    .disabled(zoom >= 8)
                    .keyboardShortcut("=")
            }
        }
    }
}
