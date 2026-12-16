import SceneSprockets
import SceneSprocketsPBR
import SwiftUI

struct ModelSurface: View {
    let scene: BuildingScene

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                let aspect = Float(proxy.size.width / proxy.size.height)
                SceneView(scene.graph, pointOfView: scene.camera, renderers: [scene.renderer])
                    .sceneCamera(override: scene.projection(aspect: aspect))
                    .sceneShadows(scene.shadows)
            }
        }
    }
}
