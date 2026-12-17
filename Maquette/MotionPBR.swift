import Foundation
import Metal
import MetalSprockets
import MetalSprocketsLighting
import MetalSprocketsPBR
import MetalSprocketsPBRShaders
import MetalSupport
import SwiftMesh
import simd
#if MAQUETTE_PROFILE
import Synchronization
#endif

/// A static, mono subset of SceneSprockets' PBRRenderer for the motion pass.
/// A stage edit creates a new model and therefore a new plan. Never mutate
/// material resources from a draw: earlier submissions can still read them.
nonisolated final class MotionPBR {
    #if MAQUETTE_PROFILE
    private final class Counter: Sendable {
        let value = Mutex(0)
    }
    private let counter = Counter()
    var completed: Int { counter.value.withLock { $0 } }
    #endif

    private let model: PBRModel
    private let geometry: PBRGeometryBuffers
    private let layout: MTLVertexDescriptor
    private let materials: ArgumentBuffer
    private let records: MTLBuffer
    private let vertex: VertexShader
    private let fragment: FragmentShader

    private struct Key: Hashable {
        let material: ObjectIdentifier
        let normals: Bool
        let tangents: Bool

        init(_ batch: PBRModel.Batch) {
            material = ObjectIdentifier(batch.material)
            normals = batch.primitive.hasNormals
            tangents = batch.primitive.hasTangents
        }
    }

    private struct Placement {
        let nodes: [Int]
        let row: DrawRow

        // Keep adjacent visible instances in one draw. A hidden instance
        // splits the range, never shifts the indices of later placements.
        func appendVisible(_ pose: PBRPose, to rows: inout [DrawRow]) {
            if nodes.count == 1 {
                if pose.isVisible(nodes[0]) { rows.append(row) }
                return
            }
            var offset = 0
            while offset < nodes.count {
                guard pose.isVisible(nodes[offset]) else {
                    offset += 1
                    continue
                }
                let start = offset
                repeat { offset += 1 } while offset < nodes.count && pose.isVisible(nodes[offset])
                var visible = row
                let base = row.instances.lowerBound
                visible.instances = (base + start)..<(base + offset)
                rows.append(visible)
            }
        }
    }

    private struct Group {
        let masked: Bool
        var placements: [Placement] = []
    }
    private let groups: [Group]

    init?(_ model: PBRModel) {
        #if MAQUETTE_PROFILE
        if ProcessInfo.processInfo.environment["MAQUETTE_FRAME_BATCHES"] == "1" { return nil }
        #endif
        let batches = model.opaqueBatches
        guard let first = batches.first, model.blendedBatches.isEmpty,
              model.restPose.materialUniforms.isEmpty, model.restPose.irradiance.isEmpty else { return nil }
        let geometry = first.primitive.geometry
        guard batches.allSatisfy({ batch in
            let p = batch.primitive
            return p.geometry === geometry && p.primitiveType == .triangle && batch.skinIndex == nil
                && p.morphTargetCount == 0 && batch.material.renderState == PBRRenderState()
                && batch.material.surfaceFunction == nil && !batch.material.isTransmissive
        }) else { return nil }
        let device = model.instanceBuffer.device
        guard let library = try? ShaderLibrary(bundle: .metalSprocketsPBRShaders(), device: device),
              let vertex: VertexShader = try? library.namespaced("PBR").vertex_main,
              let fragment: FragmentShader = try? library.namespaced("PBR").fragment_main else { return nil }
        // Thousands of placements share finishes. The primitive flags are
        // part of the shader contract even when the material is identical.
        let keys = Set(batches.map(Key.init))
        let table = ArgumentBuffer(device: device, count: keys.count, label: "Static motion materials")
        var slots: [Key: UInt32] = [:]
        var indicesByInstance = Array(repeating: UInt32.zero, count: model.opaqueInstances.count)
        var groups: [Group] = []
        for batch in batches {
            let p = batch.primitive
            let material = batch.material
            let key = Key(batch)
            let record: UInt32
            if let slot = slots[key] {
                record = slot
            } else {
                let index = slots.count
                record = UInt32(index)
                slots[key] = record
                var u = material.uniforms
                u.hasNormals = key.normals ? 1 : 0
                u.hasTangents = key.tangents ? 1 : 0
                table.set("textures", textures: material.textureBindings.map(\.texture), element: index)
                table.set("samplers", samplerStates: material.textureBindings.map(\.sampler), element: index)
                table.set("surfaceFunction", value: UInt32(0), element: index)
                table.set("uniforms", value: u, element: index)
            }
            let masked = material.uniforms.alphaMode == .mask
            let i = groups.firstIndex { $0.masked == masked } ?? groups.count
            if i == groups.count { groups.append(Group(masked: masked)) }
            let indices = p.indexStart..<(p.indexStart + p.indexCount)
            let range = batch.firstInstance..<(batch.firstInstance + batch.instanceCount)
            for index in range { indicesByInstance[index] = record }
            let row = DrawRow(geometry: .indexed(indices, baseVertex: p.baseVertex), instances: range,
                              cullMode: material.doubleSided ? .none : .back,
                              winding: batch.isMirrored ? .clockwise : .counterClockwise)
            groups[i].placements.append(Placement(nodes: batch.nodeIndices, row: row))
        }
        #if MAQUETTE_PROFILE
        precondition(groups.flatMap(\.placements).reduce(0) { $0 + $1.nodes.count } == model.opaqueInstances.count)
        print("Static PBR: batches", batches.count, "materials", table.count)
        #endif
        guard let records = try? device.makeBuffer(collection: indicesByInstance, options: .storageModeShared) else { return nil }
        self.records = records
        self.groups = groups
        self.model = model
        self.geometry = geometry
        self.layout = MTLVertexDescriptor(first.primitive.mesh.vertexDescriptor)
        self.vertex = vertex
        self.fragment = fragment
        self.materials = table
    }

    private struct List: Identifiable {
        let masked: Bool
        var id: Bool { masked }
        let rows: [DrawRow]
    }

    func draw(pose: PBRPose, origin: SIMD3<Float>, viewProjection: simd_float4x4, lighting: PBRLighting) throws -> AnyElement {
        let lists = groups.compactMap { group -> List? in
            var rows: [DrawRow] = []
            rows.reserveCapacity(group.placements.count)
            for placement in group.placements { placement.appendVisible(pose, to: &rows) }
            return rows.isEmpty ? nil : List(masked: group.masked, rows: rows)
        }
        guard !lists.isEmpty else { return EmptyElement().eraseToAnyElement() }
        // Apply the same camera-relative translation once for the whole
        // model, not by repacking a pose and a normal matrix per instance.
        var relative = matrix_identity_float4x4
        relative.columns.3 = SIMD4(-origin, 1)
        let uniforms = PBRViewUniforms(viewProjectionMatrices: (viewProjection, viewProjection),
                                       modelMatrix: relative, modelNormalMatrix: relative.inverse.transpose)
        let bindings = try PBRFrameBindings(lighting: lighting, viewProjections: [viewProjection], cameraPositions: [.zero])
        let resources = bindings.makeFrameResources()
        let clusters = try LightingClusters.binding(bindings.lightClusters, shadingOrigin: bindings.lightClusterOrigin,
                                                    device: geometry.vertexBuffer.device)
        let draws = ForEach(lists) { [self] list in
            try RenderPipeline(label: "Static motion PBR", vertexShader: vertex, fragmentShader: fragment) {
                let content = DrawList(indexBuffer: geometry.indexBuffer, indexType: .uint32, rows: list.rows)
                    .vertexBuffer(geometry.vertexBuffer, index: 0)
                    .parameter("view", value: uniforms)
                    .parameter("materials", argumentBuffer: materials)
                    .parameter("instanceRecords", buffer: records)
                    .parameter("instances", buffer: model.instanceBuffer)
                bindings.apply(to: content, frameResources: resources)
                    .parameter("lightClusterUniforms", functionType: .fragment, value: clusters.uniforms)
                    .parameter("lightClusters", functionType: .fragment, buffer: clusters.buffer)
            }
            .vertexDescriptor(layout)
            .renderPipelineDescriptorTransformer { descriptor in
                if list.masked {
                    descriptor.alphaToCoverageState = .enabled
                    descriptor.alphaToOneState = .enabled
                }
            }
            .depthCompare(function: .greater, writes: true)
        }
        #if MAQUETTE_PROFILE
        return draws.onCommandBufferCompleted { [counter] result in
            if result.isSuccess { counter.value.withLock { $0 += 1 } }
        }.eraseToAnyElement()
        #else
        return draws.eraseToAnyElement()
        #endif
    }
}
