import GeometryLite3D
import MetalSprocketsGLTF
import SceneSprockets
import SceneSprocketsPBR
import simd

struct BuildingScene {
    let graph: SceneGraph
    let camera: SceneGraph.Node
    let opening: Building.Opening
    let shadows = Shadows(intensity: 0.4, softness: 2)
    let renderer = PBRMaterialRenderer(environmentIntensity: 0.85)

    init(_ building: BuildingLoader) throws {
        opening = building.opening
        let root = SceneGraph.Node(label: "Building")
        for asset in building.assets {
            let model = try ModelFile.load(asset)
            root.addChild(model.node)
        }
        camera = .camera(.orthographic(halfHeight: opening.height / 2),
                         label: "Opening", transform: .init(storing: try opening.transform()))
        root.addChild(camera)
        root.addChild(.light(.directional(color: [1, 0.97, 0.92], intensity: 2.2),
                             label: "Soft daylight",
                             transform: .init(position: [-4, 8, 3], lookingAt: .zero)))
        graph = SceneGraph(root: root)
        graph.environment.background = .color([0.68, 0.74, 0.77, 1])
    }

    func projection(aspect: Float) -> SceneSprockets.Camera {
        // Fit the full authored frame even in a tall, narrow window.
        .orthographic(halfHeight: max(opening.height, opening.width / aspect) / 2)
    }
}
