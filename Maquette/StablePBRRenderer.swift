import MetalSprockets
import SceneSprockets
import SceneSprocketsPBR

/// SceneSprockets' renderBatches sorts transparent entries for the current
/// camera. PBRMaterialRenderer caches a full model for every ordered list,
/// while PBRRenderer independently sorts the blended draws back to front.
/// Give the cache stable input without overriding that final depth sort.
nonisolated final class StablePBRRenderer: MaterialRenderer, PrePassRenderer, BackgroundRenderer, Equatable {
    private let plants = PlantBatch()
    private let pbr: PBRMaterialRenderer

    private let skybox: Skybox?

    init(_ pbr: PBRMaterialRenderer, skybox: Skybox?) {
        self.pbr = pbr
        self.skybox = skybox
    }

    static func == (lhs: StablePBRRenderer, rhs: StablePBRRenderer) -> Bool { lhs === rhs }

    var materialType: any SceneMaterial.Type { pbr.materialType }

    func makeElement(entries: [SceneGraph.MeshEntry], context: RenderContext) throws -> AnyElement {
        if entries.first?.renderingOrder == PlantBatch.order,
           let element = try plants.element(entries: entries, context: context, renderer: pbr) {
            return element
        }
        guard entries.first?.isTransparent == true else {
            return try pbr.makeElement(entries: entries, context: context)
        }
        let stable = entries.sorted {
            ($0.nodeID, $0.submeshIndex) < ($1.nodeID, $1.submeshIndex)
        }
        return try pbr.makeElement(entries: stable, context: context)
    }

    func makePrePassElement(entries: [SceneGraph.MeshEntry], context: RenderContext,
                            viewSize: (width: Int, height: Int),
                            otherOpaqueContent: () throws -> AnyElement?) throws -> AnyElement? {
        try pbr.makePrePassElement(entries: entries, context: context, viewSize: viewSize,
                                   otherOpaqueContent: otherOpaqueContent)
    }

    func makeBackgroundElement(context: RenderContext) throws -> AnyElement? {
        skybox?.draw(context)
    }
}
