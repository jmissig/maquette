import GeometryLite3D
import MetalSprockets
import MetalSprocketsGLTF
import MetalSprocketsPBR
import SceneSprockets
import SceneSprocketsPBR
import MetalSupport
import SwiftMesh
import simd

/// One stage owns its immutable model. Only transforms and a visibility mask
/// are camera-relative. Shadow casters share compact per-primitive meshes.
nonisolated final class ResidentStage {
    // Preserve the authored draw order. Fallback opaque batches begin at
    // Int.min / 2 and blended draws follow all resident orders at zero.
    static func order(for stage: String) -> Int? {
        switch stage {
        case "ground": Int.min / 2 - 2
        case "rim": Int.min / 2 - 1
        case "surround": -2
        case "plants": -1
        default: nil
        }
    }

    static let motionMask: UInt = 1
    private static let casterMask: UInt = 2
    let model: PBRModel
    let order: Int
    private let bounds: [(Int, BoundingBox3D)]

    init(model: PBRModel, order: Int) {
        self.model = model
        self.order = order
        var boxes: [Int: BoundingBox3D] = [:]
        for instance in model.opaqueInstances {
            let node = instance.nodeIndex
            boxes[node] = boxes[node].map { $0.union(instance.worldBounds) } ?? instance.worldBounds
        }
        bounds = boxes.map { ($0.key, $0.value) }
        #if MAQUETTE_PROFILE
        print("resident", order, "nodes", bounds.count, "instances", model.opaqueInstances.count,
              "batches", model.opaqueBatches.count)
        #endif
    }

    @MainActor func makeNode(label: String) -> SceneGraph.Node {
        let root = SceneGraph.Node(label: label)
        var casters: [PBRModel.Primitive.Key: MetalMesh] = [:]
        for instance in model.opaqueInstances {
            let primitive = instance.primitive
            let caster: MetalMesh
            if let cached = casters[primitive.key] {
                caster = cached
            } else {
                // SceneSprockets 21adc347 positionBounds ignores suballocation
                // offsets. Give the graph zero-based positions and both UV sets
                // for masked shadows. The main draw keeps the original buffers.
                var source = primitive.mesh.cpuReadable()
                source.vertexDescriptor.attributes.removeAll {
                    $0.semantic != .position && $0.semantic != .texcoord(0) && $0.semantic != .texcoord(1)
                }
                caster = MetalMesh(device: source.vertexBuffer.device, attributes: source.vertexAttributeData(),
                                   submeshes: [.init(indices: source.submeshes[0].indices,
                                                     primitiveType: primitive.primitiveType)])
                casters[primitive.key] = caster
            }
            let surface = ResidentSurface(stage: self, material: PBRSceneMaterial(instance.material))
            let node = SceneGraph.Node(transform: .init(storing: instance.worldMatrix),
                                       content: .mesh(caster, material: surface))
            #if MAQUETTE_PROFILE
            precondition(node.meshBounds == primitive.bounds, "Shadow geometry differs from the PBR slice")
            #endif
            // Keep a single representative per stage for camera motion.
            // The rest are only required to feed the stationary shadow pass.
            // Every entry remains in the graph for bounds, statistics and picking.
            if !root.children.isEmpty { node.categoryBitMask = Self.casterMask }
            node.renderingOrder = order
            root.addChild(node)
        }
        return root
    }

    func draw(context: RenderContext, lighting: PBRMaterialRenderer) -> AnyElement {
        let eye = context.cameraMatrix.columns.3
        let origin = SIMD3(eye.x, eye.y, eye.z)
        var view = context.viewMatrix
        view.columns.3 = [0, 0, 0, 1]
        let volume = Frustum(viewProjection: context.projectionMatrix * view)
        var pose = model.restPose
        var visible = Array(repeating: false, count: pose.worldMatrices.count)
        for (node, box) in bounds where model.restPose.isVisible(node) {
            let relative = BoundingBox3D(min: box.min - origin, max: box.max - origin)
            guard volume.intersects(relative) else { continue }
            visible[node] = true
            pose.worldMatrices[node].columns.3 -= SIMD4(origin, 0)
        }
        pose.visibility = visible
        var light = lighting.lighting(context: context, cameraPosition: origin)
        if context.outputIsLinear {
            light.exposure = 1
            light.toneMapping = .none
            light.ambientOcclusion = nil
        }
        let draw = PBRRenderer(model: model, viewMatrix: view, projectionMatrix: context.projectionMatrix,
                               lighting: light, pose: pose)
        return ResidentDraw(draw: draw, shadow: context.shadow).eraseToAnyElement()
    }
}

nonisolated struct ResidentSurface: SceneMaterial, SamplesShadowsInShader,
    AppliesAmbientOcclusionInShader, ShadowCasterAlphaMaterial {
    let stage: ResidentStage
    let material: PBRSceneMaterial
    var shadowCasterAlpha: ShadowCasterAlpha? { material.shadowCasterAlpha }
}

/// One opaque rendering order per resident stage; all nodes have the same light mask.
/// SceneSprockets calls this for the main draw and any requested depth passes.
nonisolated final class ResidentRenderer: MaterialRenderer, Equatable {
    private let lighting: PBRMaterialRenderer
    init(lighting: PBRMaterialRenderer) { self.lighting = lighting }
    static func == (lhs: ResidentRenderer, rhs: ResidentRenderer) -> Bool { lhs === rhs }
    var materialType: any SceneMaterial.Type { ResidentSurface.self }

    func makeElement(entries: [SceneGraph.MeshEntry], context: RenderContext) throws -> AnyElement {
        guard let surface = entries.first?.material as? ResidentSurface else {
            throw PackageIssue("Missing resident material.")
        }
        return surface.stage.draw(context: context, lighting: lighting)
    }
}

private nonisolated struct ResidentDraw: Element {
    var draw: PBRRenderer
    var shadow: Shadows.Sampling?
    @MSEnvironment(\.submissionIndex) private var submissionIndex

    var body: some Element {
        var result = draw
        result.lighting.shadows = shadow?.pbrShadows(submissionIndex: submissionIndex)
        return result
    }
}
