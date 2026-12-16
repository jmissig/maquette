import GeometryLite3D
import Metal
import MetalSprocketsLighting
import SceneSprockets
import SceneSprocketsPBR
import simd

struct BuildingScene {
    let graph: SceneGraph
    let sampleCount = MTLCreateSystemDefaultDevice()?.supportsTextureSampleCount(4) == true ? 4 : 1
    let camera: SceneGraph.Node
    let initialCamera: OrbitCamera
    let shadows = Shadows(intensity: 0.88, color: [0.06, 0.09, 0.15], softness: 3)
    let renderer: PBRMaterialRenderer

    init(_ building: BuildingLoader, environment: LightingEnvironment) throws {
        renderer = PBRMaterialRenderer(environment: environment, environmentIntensity: 0.62)
        let opening = building.opening
        let pose = try opening.transform()
        let root = SceneGraph.Node(label: "Building")
        let house = SceneGraph.Node(label: "House")
        root.addChild(house)
        for (isGround, asset) in building.assets {
            let model = try ModelFile.load(asset)
            (isGround ? root : house).addChild(model.node)
        }
        let center = house.subtreeBounds.map { ($0.min + $0.max) / 2 } ?? .zero
        initialCamera = OrbitCamera(opening: pose, width: opening.width, height: opening.height,
                                    buildingCenter: center)
        camera = .camera(.orthographic(halfHeight: opening.height / 2),
                         label: "Opening", transform: .init(storing: pose))
        root.addChild(camera)
        root.addChild(.light(.directional(color: [1, 0.91, 0.79], intensity: 3.4),
                             label: "Soft daylight",
                             transform: .init(position: [-6, 7, 2], lookingAt: .zero)))
        graph = SceneGraph(root: root)
        graph.environment.background = .color([0.80, 0.79, 0.74, 1])
        graph.environment.ambientOcclusion = .init(radius: 0.65, intensity: 1.15, sampleCount: 20)
        graph.environment.contactShadows = .init(length: 0.45, thickness: 0.10, strength: 0.7)
        graph.environment.toneMapping = .pbrNeutral
    }
}
