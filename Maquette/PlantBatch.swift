import GeometryLite3D
import Metal
import MetalSprockets
import MetalSprocketsPBR
import SceneSprockets
import SceneSprocketsPBR
import SwiftMesh
import simd

/// The static plant stage reuses the same GLB primitives at many transforms.
/// Keep all placements in the scene graph (including for the shadow pass),
/// but pack each distinct geometry once, not once per tree.
nonisolated final class PlantBatch {
    static let order = -1 // after the other opaque batches, before glass

    // Imported mesh buffers can contain slices. Matching just the vertex
    // buffer would incorrectly merge materials using different index ranges.
    private struct GeometryKey: Hashable {
        let vertex: ObjectIdentifier
        let indices: ObjectIdentifier
        let offset: Int
        let count: Int
        let vertexCount: Int
        let indexType: UInt
        let primitive: UInt

        init?(_ entry: SceneGraph.MeshEntry) {
            let mesh = entry.mesh
            guard mesh.vertexBuffers.count == 1, let buffer = mesh.vertexBuffers[0],
                  mesh.vertexBufferOffsets[0, default: 0] == 0 else { return nil }
            let part = mesh.submeshes[entry.submeshIndex]
            vertex = ObjectIdentifier(buffer)
            vertexCount = mesh.vertexCount
            indices = ObjectIdentifier(part.indexBuffer)
            offset = part.indexBufferOffset
            count = part.indexCount
            indexType = part.indexType.rawValue
            primitive = part.primitiveType.rawValue
        }
    }

    private struct Placement: Equatable {
        let key: GeometryKey
        let material: ObjectIdentifier
    }
    private var cached: (revision: Int, placements: [Placement], model: PBRModel)?

    func element(entries: [SceneGraph.MeshEntry], context: RenderContext,
                 renderer: PBRMaterialRenderer) throws -> AnyElement? {
        if cached?.revision != context.revision.structure { cached = nil }
        guard context.stereoViews == nil, context.materialChannel == nil,
              context.planarReflection == nil, !context.drawsWeightedTransparency,
              let first = entries.first else { return nil }
        var placements: [Placement] = []
        var materials: [PBRMaterial] = []
        for entry in entries {
            guard entry.opacity == 1, entry.skin == nil, entry.morphTargets.isEmpty,
                  entry.levelsOfDetail.isEmpty, !entry.isTransparent,
                  let material = (entry.material as? PBRSceneMaterial)?.pbrMaterial,
                  !material.isTransmissive, let key = GeometryKey(entry) else { return nil }
            placements.append(Placement(key: key, material: ObjectIdentifier(material)))
            materials.append(material)
        }

        let layout = PBRNodeLayout(entries: entries)
        let model: PBRModel
        if let cached, cached.placements == placements {
            model = cached.model
        } else {
            let device = first.mesh.vertexBuffer.device
            var geometry = PBRGeometryBuilder(device: device)
            var unique: [GeometryKey: (index: Int, source: Int)] = [:]
            var ids: [Int] = []
            for (i, placement) in placements.enumerated() {
                let mesh = entries[i].mesh
                if let shared = unique[placement.key] {
                    guard entries[shared.source].mesh.vertexDescriptor == mesh.vertexDescriptor else { return nil }
                    ids.append(shared.index)
                } else {
                    let readable = mesh.cpuReadable()
                    let part = readable.submeshes[entries[i].submeshIndex]
                    let id = try geometry.add(attributes: readable.vertexAttributeData(), indices: part.indices,
                                              primitiveType: part.primitiveType, label: mesh.label)
                    unique[placement.key] = (id, i)
                    ids.append(id)
                }
            }
            let primitives = try geometry.build()
            var builder = PBRModelBuilder(device: device, restPose: layout.pose())
            for i in entries.indices {
                builder.addInstance(primitives[ids[i]], material: materials[i], node: i)
            }
            model = try builder.build()
            cached = (context.revision.structure, placements, model)
            #if MAQUETTE_PROFILE
            print("plants", entries.count, "placements", unique.count, "primitives", model.opaqueBatches.count, "batches")
            #endif
        }
        let eye = context.cameraMatrix.columns.3
        let origin = SIMD3(eye.x, eye.y, eye.z)
        var rotation = context.viewMatrix
        rotation.columns.3 = [0, 0, 0, 1]
        // The framework culls whole batches. Mask placements individually
        // so a distant grove isn't drawn because one tree enters the frame.
        var pose = layout.pose(cameraPosition: origin)
        let frustum = Frustum(viewProjection: context.projectionMatrix * rotation)
        pose.visibility = entries.enumerated().map { i, entry in
            guard let bounds = entry.meshBounds else { return true }
            return frustum.intersects(bounds.transformed(by: pose.worldMatrices[i]))
        }
        let draw = PBRRenderer(model: model, viewMatrix: rotation, projectionMatrix: context.projectionMatrix,
                               lighting: renderer.lighting(context: context, cameraPosition: origin),
                               pose: pose)
        return PlantDraw(draw: draw, shadow: context.shadow).eraseToAnyElement()
    }
}

// The shadow texture rotates with the command submission, not the camera.
private nonisolated struct PlantDraw: Element {
    var draw: PBRRenderer
    var shadow: Shadows.Sampling?
    @MSEnvironment(\.submissionIndex) private var submissionIndex

    var body: some Element {
        var result = draw
        result.lighting.shadows = shadow?.pbrShadows(submissionIndex: submissionIndex)
        return result
    }
}
