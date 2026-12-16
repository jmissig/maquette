import SceneSprockets
import SceneSprocketsPBR
import SwiftUI

/// One renderer per open scene so its GPU caches survive SwiftUI updates.
struct ModelSurface: View {
    let graph: SceneGraph
    let camera: SceneGraph.Node
    @State private var renderer = PBRMaterialRenderer(environmentIntensity: 0.85)

    var body: some View {
        SceneView(graph, pointOfView: camera, renderers: [renderer])
            .sceneShadows(.init(intensity: 0.4, softness: 2))
    }
}
