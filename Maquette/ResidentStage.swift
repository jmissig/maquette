import GeometryLite3D
import MetalSprockets
import MetalSprocketsGLTF
import MetalSprocketsPBR
import SceneSprockets
import SceneSprocketsPBR
import MetalSupport
import SwiftMesh
import simd
#if MAQUETTE_PROFILE
import Synchronization
#endif

/// One stage owns its immutable model. Only transforms and a visibility mask
/// are camera-relative. Shadow casters share compact per-primitive meshes.
nonisolated final class ResidentStage {
    // Preserve the authored draw order. Fallback opaque batches begin at
    // Int.min / 2 and blended draws follow all resident orders at zero.
    static func order(for stage: String) -> Int? {
        switch stage {
        case "ground": Int.min / 2 - 512
        case "rim": Int.min / 2 - 256
        case "exterior": -4_000_000
        case "shared": -3_000_000
        case "interior": -2_000_000
        case "neighborhood": -1_000_000
        case "surround": -512
        case "plants": -256
        default: nil
        }
    }

    static let motionMask: UInt = 1
    private let motion: MotionMatte?
    #if MAQUETTE_PROFILE
    // Read on the profiling thread only after synchronous frame completion.
    private let usedMatte = Mutex(false)
    var completedPBR: Int { motion?.completedPBR ?? 0 }
    var renderedMatte: Bool { usedMatte.withLock { $0 } }
    #endif
    let model: PBRModel
    let order: Int
    private let bounds: [(Int, BoundingBox3D, Int)]
    private let slotCount: Int

    init(model: PBRModel, order: Int, slots: [Int: Int]) {
        slotCount = (slots.values.max() ?? 0) + 1
        motion = MotionMatte(model, foliage: order == Self.order(for: "plants"))
        self.model = model
        self.order = order
        var boxes: [Int: BoundingBox3D] = [:]
        for instance in model.opaqueInstances {
            let node = instance.nodeIndex
            boxes[node] = boxes[node].map { $0.union(instance.worldBounds) } ?? instance.worldBounds
        }
        bounds = boxes.map { ($0.key, $0.value, slots[$0.key] ?? 0) }
        #if MAQUETTE_PROFILE
        print("resident", order, "matte", motion?.batchCount ?? 0, "nodes", bounds.count, "instances", model.opaqueInstances.count,
              "batches", model.opaqueBatches.count)
        #endif
    }

    // Use this frame's immutable presentation, not mutable graph state. Each
    // independently visible group contributes one representative even in motion.
    // Slot zero is ordinary scenery. Missing groups are hidden.
    func activeSlots(_ entries: [SceneGraph.MeshEntry], cut: CutMask? = nil) -> [Bool] {
        var active = Array(repeating: false, count: slotCount)
        active[0] = true
        if slotCount > 1 {
            for entry in entries where entry.categoryBitMask & Self.motionMask != 0 {
                if let surface = entry.material as? ResidentSurface, cut?.hidden.contains(entry.nodeID) != true {
                    active[surface.slot] = true
                }
            }
        }
        return active
    }

    func draw(entries: [SceneGraph.MeshEntry], cut: CutMask?, context: RenderContext, lighting: PBRMaterialRenderer) -> AnyElement {
        let active = activeSlots(entries, cut: cut)
        let eye = context.cameraMatrix.columns.3
        let origin = SIMD3(eye.x, eye.y, eye.z)
        var view = context.viewMatrix
        view.columns.3 = [0, 0, 0, 1]
        let volume = Frustum(viewProjection: context.projectionMatrix * view)
        var pose = model.restPose
        var visible = Array(repeating: false, count: pose.worldMatrices.count)
        for (node, box, slot) in bounds where active[slot] && model.restPose.isVisible(node) {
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
        if context.categoryBitMask == Self.motionMask, !context.outputIsLinear, context.shadow == nil,
           let fast = motion?.draw(pose: pose, origin: origin, view: view, projection: context.projectionMatrix, lighting: light) {
            #if MAQUETTE_PROFILE
            usedMatte.withLock { $0 = true }
            #endif
            return fast
        }
        let draw = PBRRenderer(model: model, viewMatrix: view, projectionMatrix: context.projectionMatrix,
                               lighting: light, pose: pose)
        return ResidentDraw(draw: draw, shadow: context.shadow).eraseToAnyElement()
    }
}

nonisolated struct ResidentSurface: SceneMaterial, SamplesShadowsInShader,
    AppliesAmbientOcclusionInShader, ShadowCasterAlphaMaterial {
    let stage: ResidentStage
    let slot: Int
    let material: PBRSceneMaterial
    var shadowCasterAlpha: ShadowCasterAlpha? { material.shadowCasterAlpha }
}

/// One opaque rendering order per resident stage; all nodes have the same light mask.
/// SceneSprockets calls this for the main draw and any requested depth passes.
nonisolated struct ResidentRenderer: MaterialRenderer, Equatable {
    var cut: CutMask?
    private let lighting: PBRMaterialRenderer
    init(lighting: PBRMaterialRenderer) { self.lighting = lighting }
    static func == (lhs: ResidentRenderer, rhs: ResidentRenderer) -> Bool { lhs.lighting === rhs.lighting && lhs.cut === rhs.cut }
    var materialType: any SceneMaterial.Type { ResidentSurface.self }

    func makeElement(entries: [SceneGraph.MeshEntry], context: RenderContext) throws -> AnyElement {
        guard let surface = entries.first?.material as? ResidentSurface else {
            throw PackageIssue("Missing resident material.")
        }
        // Each slot has one motion representative, even when all slots
        // are hidden. Keep the stage owner but omit hidden representatives.
        return surface.stage.draw(entries: entries, cut: cut, context: context, lighting: lighting)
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
