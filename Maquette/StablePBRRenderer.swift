import MetalSprockets
import MetalSprocketsPBR
import SceneSprockets
import SceneSprocketsPBR

nonisolated final class CutMask {
    let hidden: Set<SceneGraph.Node.ID>
    init(hidden: Set<SceneGraph.Node.ID>) { self.hidden = hidden }
}

/// SceneSprockets' renderBatches sorts transparent entries for the current
/// camera. PBRMaterialRenderer caches a full model for every ordered list,
/// while PBRRenderer independently sorts the blended draws back to front.
/// Give the cache stable input without overriding that final depth sort.
nonisolated struct StablePBRRenderer: MaterialRenderer, PrePassRenderer, BackgroundRenderer, Equatable {
    var cut: CutMask?
    private let sections = SectionBatches()
    private let plants = PlantBatch()
    private let pbr: PBRMaterialRenderer

    private let skybox: Skybox?

    init(_ pbr: PBRMaterialRenderer, skybox: Skybox?) {
        self.pbr = pbr
        self.skybox = skybox
    }

    static func == (lhs: StablePBRRenderer, rhs: StablePBRRenderer) -> Bool { lhs.sections === rhs.sections && lhs.cut === rhs.cut }

    var materialType: any SceneMaterial.Type { pbr.materialType }

    func makeElement(entries: [SceneGraph.MeshEntry], context: RenderContext) throws -> AnyElement {
        if entries.first?.renderingOrder == PlantBatch.order,
           let element = try plants.element(entries: entries, context: context, renderer: pbr) {
            return element
        }
        let stable = entries.first?.isTransparent == true ? entries.sorted {
            ($0.nodeID, $0.submeshIndex) < ($1.nodeID, $1.submeshIndex)
        } : entries
        sections.prepare(for: context.revision.structure)
        if let cut {
            return try sections.draw(stable, cut: cut, context: context, lighting: pbr)
        }
        return try pbr.makeElement(entries: stable, context: context)
    }

    func makePrePassElement(entries: [SceneGraph.MeshEntry], context: RenderContext,
                            viewSize: (width: Int, height: Int),
                            otherOpaqueContent: () throws -> AnyElement?) throws -> AnyElement? {
        let visible = cut.map { mask in entries.filter { !mask.hidden.contains($0.nodeID) } } ?? entries
        return try pbr.makePrePassElement(entries: visible, context: context, viewSize: viewSize,
                                          otherOpaqueContent: otherOpaqueContent)
    }

    func makeBackgroundElement(context: RenderContext) throws -> AnyElement? {
        skybox?.draw(context)
    }
}

/// For cutaways without a shadow pass. Filtering the array before calling PBRMaterialRenderer would
/// cache another copy of the geometry for every combination of lowered walls.
/// Keep one packed source and at most one filtered instance list per batch
/// on the draw thread. A turn without a visibility change updates only the pose.
private nonisolated final class SectionBatches {
    private struct Key: Hashable {
        let node: SceneGraph.Node.ID
        let submesh: Int
    }
    private var revision: Int?
    private var models: [[Key]: PBRModel] = [:]
    private var lists: [[Key]: (visible: [Bool], model: PBRModel)] = [:]

    func prepare(for structure: Int) {
        guard revision != structure else { return }
        models.removeAll()
        lists.removeAll()
        revision = structure
    }

    func draw(_ entries: [SceneGraph.MeshEntry], cut: CutMask, context: RenderContext,
              lighting: PBRMaterialRenderer) throws -> AnyElement {
        guard entries.allSatisfy({ entry in
            entry.skin == nil && entry.morphTargets.isEmpty && entry.opacity == 1 &&
                (entry.material as? PBRSceneMaterial)?.pbrMaterial.isTransmissive == false
        }) else {
            return try lighting.makeElement(entries: entries.filter { !cut.hidden.contains($0.nodeID) }, context: context)
        }
        let keys = entries.map { Key(node: $0.nodeID, submesh: $0.submeshIndex) }
        let layout = PBRNodeLayout(entries: entries)
        var model: PBRModel
        if let cached = models[keys] {
            model = cached
        } else {
            model = try PBRSceneGraphModelBuilder().makeModel(entries: entries, layout: layout)
            models[keys] = model
        }
        let eye = context.cameraMatrix.columns.3
        let origin = SIMD3(eye.x, eye.y, eye.z)
        var view = context.viewMatrix
        view.columns.3 = [0, 0, 0, 1]
        let pose = layout.pose(cameraPosition: origin)
        let visible = entries.map { !cut.hidden.contains($0.nodeID) }
        // Maintain first-visible material order for coincident surfaces.
        // Reuse the packed vertices; only the instance list changes.
        if let list = lists[keys], list.visible == visible {
            model = list.model
        } else if visible.contains(false) {
            guard visible.contains(true) else { return EmptyElement().eraseToAnyElement() }
            var builder = PBRModelBuilder(device: model.instanceBuffer.device, restPose: model.restPose)
            let instances = (model.opaqueInstances + model.blendedInstances).sorted { $0.nodeIndex < $1.nodeIndex }
            for item in instances where visible[item.nodeIndex] {
                builder.addInstance(item.primitive, material: item.material, node: item.nodeIndex,
                                    instanceMatrix: item.instanceMatrix)
            }
            model = try builder.build()
            lists[keys] = (visible, model)
        }
        var draw = PBRRenderer(model: model, viewMatrix: view, projectionMatrix: context.projectionMatrix,
                               lighting: lighting.lighting(context: context, cameraPosition: origin), pose: pose)
        draw.drawsWeightedTransparency = context.drawsWeightedTransparency
        return draw.eraseToAnyElement()
    }
}
