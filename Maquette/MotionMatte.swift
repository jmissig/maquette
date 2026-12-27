import Foundation
import SwiftMesh
import MetalSupport
import Metal
import MetalSprockets
import MetalSprocketsPBR
import simd

/// A single daylight approximation for rough, nonmetallic surfaces during interaction.
/// The stationary scene, depth passes and complex materials always use PBR.
nonisolated struct MotionMatte {
    private let vertex: VertexShader
    private let fragment: FragmentShader
    private let geometry: PBRGeometryBuffers
    private let layout: MTLVertexDescriptor

    private let surfaces: ArgumentBuffer
    private let placements: [Transform]
    private let batches: [PBRModel.Batch]
    #if MAQUETTE_PROFILE
    var batchCount: Int { batches.count }
    var completedPBR: Int { prepared?.completed ?? 0 }
    #endif
    private let remainder: PBRModel?
    private let prepared: MotionPBR?

    init?(_ model: PBRModel, foliage: Bool) {
        #if MAQUETTE_PROFILE
        if ProcessInfo.processInfo.environment["MAQUETTE_REFERENCE"] == "1" { return nil }
        #endif
        guard let first = model.opaqueBatches.first else { return nil }
        let geometry = first.primitive.geometry
        // Preserve expensive effects and small, exceptional materials on the
        // PBR path. A few dense finishes dominate the cost of the house.
        var totals: [ObjectIdentifier: Int] = [:]
        for batch in model.opaqueBatches {
            totals[ObjectIdentifier(batch.material), default: 0] += batch.primitive.indexCount / 3 * batch.instanceCount
        }
        func eligible(_ batch: PBRModel.Batch) -> Bool {
            let u = batch.material.uniforms
            return batch.primitive.geometry === geometry && batch.primitive.primitiveType == .triangle
                && batch.primitive.hasNormals && batch.material.surfaceFunction == nil
                && (foliage || totals[ObjectIdentifier(batch.material), default: 0] >= 20_000)
                && batch.material.renderState == PBRRenderState()
                && u.specularGlossiness == 0 && u.volumeScatter == 0 && u.retroreflectionFactor == 0
                && u.subsurfaceStrength == 0 && u.ior == 1.5 && u.specularFactor == 1
                && u.specularColorFactor == SIMD3<Float>(repeating: 1)
                && u.unlit == 0 && u.metallicFactor == 0 && u.roughnessFactor >= 0.6
                && u.emissive.enabled == 0 && u.normal.enabled == 0 && u.occlusion.enabled == 0
                && u.metallicRoughness.enabled == 0 && u.clearcoatFactor == 0
                && u.sheenColorFactor == .zero && u.iridescenceFactor == 0 && u.anisotropyStrength == 0
                && u.specular.enabled == 0 && u.specularColor.enabled == 0
                && u.transmissionFactor == 0 && u.diffuseTransmissionFactor == 0
        }
        batches = model.opaqueBatches.filter(eligible)
        guard !batches.isEmpty,
              let library = try? ShaderLibrary(bundle: .main, device: model.instanceBuffer.device),
              let vertex: VertexShader = try? library.maquetteMatteVertex,
              let fragment: FragmentShader = try? library.maquetteMatteFragment else { return nil }
        if batches.count < model.opaqueBatches.count {
            var builder = PBRModelBuilder(device: model.instanceBuffer.device, restPose: model.restPose)
            for batch in model.opaqueBatches where !eligible(batch) {
                for (node, local) in zip(batch.nodeIndices, batch.instanceMatrices) {
                    builder.addInstance(batch.primitive, material: batch.material, node: node, instanceMatrix: local)
                }
            }
            guard let other = try? builder.build() else { return nil }
            remainder = other
        } else {
            remainder = nil
        }
        #if MAQUETTE_PROFILE
        let count = batches.reduce(0) { $0 + $1.instanceCount }
        precondition(count + (remainder?.opaqueInstances.count ?? 0) == model.opaqueInstances.count)
        #endif
        let countOfMaterials = Set(batches.map { ObjectIdentifier($0.material) }).count
        let table = ArgumentBuffer(device: model.instanceBuffer.device, count: countOfMaterials, label: "Static matte materials")
        var slots: [ObjectIdentifier: UInt32] = [:]
        let materialIndices: [UInt32] = batches.map { batch in
            let key = ObjectIdentifier(batch.material)
            if let index = slots[key] { return index }
            let index = slots.count
            let u = batch.material.uniforms
            let texture = batch.material.textureBindings[0]
            let slot = u.baseColor
            let surface = Surface(factor: u.baseColorFactor, uv: slot.transform,
                options: [u.alphaMode == .mask ? u.alphaCutoff : -1, Float(slot.texCoord), Float(slot.enabled), 0],
                emission: SIMD4(u.emissiveFactor * u.emissiveStrength, 0))
            table.set("surface", value: surface, element: index)
            table.set("albedo", texture: texture.texture, element: index)
            table.set("filtering", samplerState: texture.sampler, element: index)
            slots[key] = UInt32(index)
            return UInt32(index)
        }
        // A placement edit builds a new stage. Only visibility and the camera
        // origin change during motion, not the world or normal transforms.
        var records: [Transform] = []
        records.reserveCapacity(batches.reduce(0) { $0 + $1.instanceCount })
        for (batch, material) in zip(batches, materialIndices) {
            for (node, local) in zip(batch.nodeIndices, batch.instanceMatrices) {
                let world = model.restPose.worldMatrices[node] * local
                let n = world.inverse.transpose
                records.append(Transform(world: world, normal: simd_float3x3(
                    SIMD3(n.columns.0.x, n.columns.0.y, n.columns.0.z),
                    SIMD3(n.columns.1.x, n.columns.1.y, n.columns.1.z),
                    SIMD3(n.columns.2.x, n.columns.2.y, n.columns.2.z)), material: material))
            }
        }
        placements = records
        surfaces = table
        prepared = remainder.flatMap(MotionPBR.init)
        self.geometry = geometry
        layout = MTLVertexDescriptor(first.primitive.mesh.vertexDescriptor)
        self.vertex = vertex
        self.fragment = fragment
    }

    // Keep these two layouts in sync with MotionMatte.metal.
    private struct Transform {
        var world: simd_float4x4
        var normal: simd_float3x3
        var material: UInt32
    }

    private struct Surface {
        var factor: SIMD4<Float>
        var uv: simd_float3x3
        var options: SIMD4<Float>
        var emission: SIMD4<Float>
    }

    func draw(pose: PBRPose, origin: SIMD3<Float>, view: simd_float4x4, projection: simd_float4x4, lighting: PBRLighting) -> AnyElement? {
        guard lighting.toneMapping == .pbrNeutral, lighting.ambientOcclusion == nil,
              lighting.lights.count == 1, let sun = lighting.lights.first, sun.type == .directional else { return nil }
        var rows: [DrawRow] = []
        rows.reserveCapacity(batches.count)
        // Offset once per visible instance, not once per vertex. Keep each
        // batch contiguous even when the frustum skips intervening nodes.
        var transforms: [Transform] = []
        transforms.reserveCapacity(placements.count)
        var index = 0
        for batch in batches {
            let start = transforms.count
            for node in batch.nodeIndices {
                if pose.isVisible(node) {
                    var placement = placements[index]
                    placement.world.columns.3 -= SIMD4(origin, 0)
                    transforms.append(placement)
                }
                index += 1
            }
            guard transforms.count > start else { continue }
            let p = batch.primitive
            rows.append(DrawRow(
                geometry: .indexed(p.indexStart..<(p.indexStart + p.indexCount), baseVertex: p.baseVertex),
                instances: start..<transforms.count, cullMode: batch.material.doubleSided ? .none : .back,
                winding: batch.isMirrored ? .clockwise : .counterClockwise))
        }
        guard !rows.isEmpty else { return nil }
        let matte = MatteDraw(shader: self, rows: rows, transforms: transforms, projection: projection * view,
                              sun: SIMD4(-sun.direction, lighting.environmentIntensity),
                              color: SIMD4(sun.color * sun.intensity, lighting.exposure))
        guard let remainder else { return matte.eraseToAnyElement() }
        if let prepared, let draw = try? prepared.draw(pose: pose, origin: origin, viewProjection: projection * view, lighting: lighting) {
            return try? MetalSprockets.Group {
                matte
                draw
            }.eraseToAnyElement()
        }
        return try? MetalSprockets.Group {
            matte
            PBRRenderer(model: remainder, viewMatrix: view, projectionMatrix: projection, lighting: lighting, pose: pose)
        }.eraseToAnyElement()
    }

    private struct MatteDraw: Element {
        let shader: MotionMatte
        let rows: [DrawRow]
        let transforms: [Transform]
        let projection: simd_float4x4
        let sun, color: SIMD4<Float>

        var body: some Element {
            get throws {
                try RenderPipeline(label: "Moving matte surfaces", vertexShader: shader.vertex,
                                   fragmentShader: shader.fragment) {
                    DrawList(indexBuffer: shader.geometry.indexBuffer, indexType: .uint32, rows: rows)
                        .vertexBuffer(shader.geometry.vertexBuffer, index: 0)
                        .parameter("materials", argumentBuffer: shader.surfaces)
                        .parameter("transforms", values: transforms)
                        .parameter("projection", value: projection)
                        .parameter("sun", value: sun)
                        .parameter("radiance", value: color)
                }
                .vertexDescriptor(shader.layout)
                .renderPipelineDescriptorTransformer { descriptor in
                    descriptor.alphaToCoverageState = .enabled
                    descriptor.alphaToOneState = .enabled
                }
                .depthCompare(function: .greater, writes: true)
            }
        }
    }
}
