import Foundation
import GeometryLite3D
import Metal
import MetalSprocketsPBR
import MetalSupport
import SceneSprockets
import SceneSprocketsPBR
import SwiftMesh
import simd

/// Stage-local source handles survive a new section or draw order. Only an
/// authored ID may cross the document boundary.
struct Placement: Hashable {
    let stage: String
    let node: Int
    let object: Building.Object?
    enum Selection: Hashable {
        case assembly(String), object(String)
    }
    var selection: Selection? {
        guard let object, let id = object.id else { return nil }
        return object.assembly.map(Selection.assembly) ?? .object(id)
    }
}

/// Original geometry and graph meshes are immutable. A structural edit prepares
/// a new list of placements; previously submitted frames keep their old snapshot.
final class StageContents {
    let info: Building.Stage
    var label: String { info.id }
    let order: Int
    let original: PBRModel
    let handles: [Int: Placement]
    private let seasonal: Bool
    private let siteMemberships: Set<[String]>
    private let siteGroups: [Int: String]
    private let graphMeshes: [PBRModel.Primitive.Key: MetalMesh]
    let root = SceneGraph.Node()
    var picking: [SceneGraph.Node.ID: Placement] { current?.picking ?? [:] }

    init(_ model: PBRModel, stage: Building.Stage, order: Int) throws {
        info = stage
        seasonal = stage.objects?.contains { $0.seasons != nil } == true
        siteMemberships = stage.isBuilding ? [] : Set(stage.objects?.compactMap(\.visibleOn) ?? [])
        self.order = order
        original = model
        let tags = Dictionary(uniqueKeysWithValues: (stage.objects ?? []).map { ($0.node, $0) })
        var meshes: [PBRModel.Primitive.Key: MetalMesh] = [:]
        var placements: [Int: Placement] = [:]
        for item in model.blendedInstances + model.opaqueInstances {
            let index = item.nodeIndex
            placements[index] = Placement(stage: stage.id, node: index, object: tags[index])
            let primitive = item.primitive
            guard meshes[primitive.key] == nil else { continue }
            // SceneSprockets 21adc347 bounds and graph packing expect zero
            // offsets. Glass needs all channels; casters only positions and UV.
            meshes[primitive.key] = Self.graphMesh(primitive, full: item.material.isBlended)
        }
        guard tags.keys.allSatisfy({ placements[$0] != nil }) else {
            throw PackageIssue("Object metadata references a missing placement.")
        }
        handles = placements
        var groups = [Int: String]()
        for (index, members) in (stage.isoBlockers ?? []).enumerated() {
            for member in members {
                guard placements[member] != nil else { throw PackageIssue("Missing Iso scenery placement.") }
                groups[member] = "iso-site:\(stage.id):\(index)"
            }
        }
        siteGroups = groups
        graphMeshes = meshes
    }

    private static func graphMesh(_ primitive: PBRModel.Primitive, full: Bool) -> MetalMesh {
        autoreleasepool {
            var source = primitive.mesh.cpuReadable()
            if !full {
                source.vertexDescriptor.attributes.removeAll {
                    $0.semantic != .position && $0.semantic != .texcoord(0) && $0.semantic != .texcoord(1)
                }
            }
            return MetalMesh(device: source.vertexBuffer.device,
                attributes: source.vertexAttributeData(), submeshes: [
                    .init(indices: source.submeshes[0].indices, primitiveType: primitive.primitiveType)
                ])
        }
    }

    struct Edit: Equatable {
        var cut = Cutaway.Decision()
        var hiddenRooms: Set<String> = []
        var highlight: Placement.Selection?
        var translucent: Set<Placement.Selection> = []
        var hiddenLayers: Set<String> = []
        var transforms: [String: simd_float4x4] = [:]
        var hiddenParts: Set<String> = []
        var offsets: [Placement.Selection: SIMD3<Float>] = [:]
    }

    // Ghosting is a uniform tint, not authored glass. OPAQUE may have
    // arbitrary alpha in every channel, including texture and vertex color.
    static func ghost(_ material: PBRMaterial) -> PBRMaterial {
        var uniforms = material.uniforms
        if uniforms.alphaMode == .opaque {
            uniforms.baseColor.enabled = 0
            uniforms.baseColorFactor.w = 0.35
        } else {
            uniforms.baseColorFactor.w *= 0.35
        }
        uniforms.alphaMode = .blend
        return material.with(uniforms: uniforms)
    }

    private struct Variant: Hashable {
        let source: ObjectIdentifier
        let highlight, translucent: Bool
    }

    var cutaway: Cutaway?
    func blockers(on floor: String) -> [String: Cutaway.Blocker] {
        current?.candidates[floor] ?? [:]
    }

    // The same node owns picking and shadow casting in both paths. Switch
    // material only at fade boundaries; intermediate steps edit parent opacity.
    struct FadeProxy {
        let node: SceneGraph.Node
        let resident: ResidentSurface
        let compact, full: MetalMesh
        let mask: UInt

        func transition(_ fading: Bool) {
            node.categoryBitMask = fading ? .max : mask
            node.renderingOrder = fading ? 0 : resident.stage.order
            if fading {
                node.content = .mesh(full, material: resident.material)
            } else {
                node.content = .mesh(compact, material: resident)
            }
        }
    }

    func setOpacity(_ opacity: Float, group: String) {
        guard let node = current?.movingParts[group] else { return }
        let fading = opacity > 0 && opacity < 1
        if fading != (node.opacity > 0 && node.opacity < 1) {
            for proxy in current?.proxies[group] ?? [] { proxy.transition(fading) }
        }
        if node.opacity != opacity { node.opacity = opacity }
        if node.isVisible != (opacity > 0) { node.isVisible = opacity > 0 }
    }

    func settle(_ lowered: Set<String>) {
        guard let current else { return }
        for id in current.movingParts.keys { setOpacity(lowered.contains(id) ? 0 : 1, group: id) }
    }

    private var current: Snapshot?
    private var previous: Snapshot?

    struct Snapshot {
        let floor: Building.Floor?
        let edit: Edit
        let season: Building.Season
        let group = SceneGraph.Node()
        var movingParts: [String: SceneGraph.Node] = [:]
        var candidates: [String: [String: Cutaway.Blocker]] = [:]
        var proxies: [String: [FadeProxy]] = [:]
        var expanded: [PBRModel.Primitive.Key: MetalMesh] = [:]
        var picking: [SceneGraph.Node.ID: Placement] = [:]
    }

    // Two cuts may share a site batch even if the house sections differ.
    private func changesSection(from old: Building.Floor?, to new: Building.Floor?) -> Bool {
        guard old != new else { return false }
        if info.isBuilding { return true }
        if !siteGroups.isEmpty && (old?.cutY == nil) != (new?.cutY == nil) { return true }
        return siteMemberships.contains { membership in
            return old.map { membership.contains($0.id) } != new.map { membership.contains($0.id) }
        }
    }

    // Compare against the actual snapshot, not the viewer's last floor:
    // a hidden skin may have skipped any number of edits and floor changes.
    private func matches(_ snapshot: Snapshot, _ edit: Edit, _ season: Building.Season) -> Bool {
        if seasonal && snapshot.season != season { return false }
        let old = snapshot.edit
        if old == edit { return true }
        let rooms = old.hiddenRooms.symmetricDifference(edit.hiddenRooms)
        let layers = old.hiddenLayers.symmetricDifference(edit.hiddenLayers)
        return !handles.values.contains { handle in
            if let ids = handle.object?.rooms, !rooms.isDisjoint(with: ids) { return true }
            if let ids = handle.object?.layers, !layers.isDisjoint(with: ids) { return true }
            if let id = handle.object?.id, old.transforms[id] != edit.transforms[id]
                || old.hiddenParts.contains(id) != edit.hiddenParts.contains(id) { return true }
            guard let key = handle.selection else { return false }
            return old.offsets[key] != edit.offsets[key]
                || old.translucent.contains(key) != edit.translucent.contains(key)
                || (old.highlight == key) != (edit.highlight == key)
        }
    }

    func needsUpdate(_ edit: Edit, floor: Building.Floor?, season: Building.Season) -> Bool {
        guard let current else { return true }
        return changesSection(from: current.floor, to: floor) || !matches(current, edit, season)
    }

    func prepare(_ edit: Edit, floor: Building.Floor?, season: Building.Season) throws -> Snapshot {
        if let previous, !changesSection(from: previous.floor, to: floor), matches(previous, edit, season) {
            return previous
        }
        let level = info.isBuilding ? cutaway?.levels.first(where: { $0.floor == floor?.id }) : nil
        let bindings = level?.bindings ?? [:]
        var blockers: [String: Cutaway.Blocker] = [:]
        var result = Snapshot(floor: floor, edit: edit, season: season)
        var variants: [Variant: PBRMaterial] = [:]
        var sectionOrder = order + 1
        var sectionVertices = 0
        var pose = original.restPose
        for (index, handle) in handles {
            // Apply the shared world-space change before clipping and building
            // both the graph proxies and resident draw records.
            if let id = handle.object?.id, let transform = edit.transforms[id] {
                pose.worldMatrices[index] = transform * pose.worldMatrices[index]
            }
            guard let key = handle.selection, let delta = edit.offsets[key] else { continue }
            pose.worldMatrices[index].columns.3 += SIMD4(delta, 0)
        }
        var builder = PBRModelBuilder(device: original.instanceBuffer.device, restPose: pose)
        var opaque: [(SceneGraph.Node, MetalMesh, PBRSceneMaterial, PBRModel.Primitive, Int)] = []
        for item in original.opaqueInstances + original.blendedInstances {
            guard let handle = handles[item.nodeIndex], let mesh = graphMeshes[item.primitive.key],
                  pose.isVisible(item.nodeIndex) else { continue }
            if let id = handle.object?.id, edit.hiddenParts.contains(id) { continue }
            if let seasons = handle.object?.seasons, !seasons.contains(season) { continue }
            if let layers = handle.object?.layers, !edit.hiddenLayers.isDisjoint(with: layers) { continue }
            if let rooms = handle.object?.rooms, !edit.hiddenRooms.isDisjoint(with: rooms) { continue }
            let matrix = pose.worldMatrices[item.nodeIndex] * item.instanceMatrix
            var section: MetalMesh?
            if !info.isBuilding {
                // Site membership is literal, including the opening view.
                // Never slice the hillside or neighboring buildings at house height.
                if let ids = handle.object?.visibleOn, let floor, !ids.contains(floor.id) { continue }
            } else if let floor, let ceiling = floor.cutY {
                let membership = handle.object?.visibleOn
                guard membership?.contains(floor.id) != false else { continue }
                if membership == nil {
                    let box = item.primitive.bounds.transformed(by: matrix)
                    if box.min.y > ceiling { continue }
                    if box.max.y > ceiling, item.primitive.primitiveType == .triangle {
                        let normal = SIMD3(matrix.columns.0.y, matrix.columns.1.y, matrix.columns.2.y)
                        guard let slice = item.primitive.mesh.cpuReadable().section(normal: normal, limit: ceiling - matrix.columns.3.y) else { continue }
                        section = slice
                    }
                }
            }
            var finish = item.material
            var surfaceMesh = mesh
            if let key = handle.selection, edit.highlight == key || edit.translucent.contains(key) {
                let variant = Variant(source: ObjectIdentifier(finish), highlight: edit.highlight == key,
                                      translucent: edit.translucent.contains(key))
                if let cached = variants[variant] {
                    finish = cached
                } else {
                    var uniforms = finish.uniforms
                    if variant.highlight {
                        // Unlit surfaces ignore emission. Supply a visible base
                        // tint as well, independent of authored emissive maps.
                        uniforms.baseColorFactor.x = 1
                        uniforms.baseColorFactor.y = 0.42
                        uniforms.baseColorFactor.z = 0.05
                        uniforms.emissiveFactor = [0.3, 0.13, 0]
                        uniforms.emissiveStrength = 1
                        uniforms.emissive.enabled = 0
                        if uniforms.alphaMode == .opaque { uniforms.baseColor.enabled = 0 }
                    }
                    finish = finish.with(uniforms: uniforms)
                    if variant.translucent { finish = Self.ghost(finish) }
                    variants[variant] = finish
                }
                if section == nil && finish.isBlended && !item.material.isBlended {
                    let id = item.primitive.key
                    surfaceMesh = result.expanded[id] ?? current?.expanded[id] ?? Self.graphMesh(item.primitive, full: true)
                    result.expanded[id] = surfaceMesh
                }
            }
            // Keep the static batch intact across camera changes. The foot
            // of a wall is always present; only its complementary upper slice
            // belongs to the same opacity parent as doors, glass and trim.
            var owner = result.group
            if floor?.cutY != nil, cutaway != nil, let group = siteGroups[item.nodeIndex] {
                let box = item.primitive.bounds.transformed(by: matrix)
                let other = blockers[group]
                blockers[group] = .init(min: simd_min(box.min, other?.min ?? box.min),
                                        max: simd_max(box.max, other?.max ?? box.max))
                if let existing = result.movingParts[group] {
                    owner = existing
                } else {
                    owner = SceneGraph.Node()
                    result.group.addChild(owner)
                    result.movingParts[group] = owner
                }
            }
            if let id = handle.object?.id, let binding = bindings[id] {
                let box = item.primitive.bounds.transformed(by: matrix)
                if binding.low == nil || box.max.y > (binding.low ?? 0) {
                    let parent: SceneGraph.Node
                    if let existing = result.movingParts[binding.group] {
                        parent = existing
                    } else {
                        parent = SceneGraph.Node()
                        result.group.addChild(parent)
                        result.movingParts[binding.group] = parent
                    }
                    let source = section ?? result.expanded[item.primitive.key] ?? Self.graphMesh(item.primitive, full: true)
                    if section == nil { result.expanded[item.primitive.key] = source }
                    let material = PBRSceneMaterial(finish)
                    func add(_ piece: MetalMesh, to owner: SceneGraph.Node) {
                        let node = SceneGraph.Node(transform: .init(storing: matrix))
                        node.content = .mesh(piece, material: material)
                        if !finish.isBlended {
                            if sectionVertices + piece.vertexCount > BuildingScene.vertexBudget {
                                sectionOrder += 1
                                sectionVertices = 0
                            }
                            sectionVertices += piece.vertexCount
                            node.renderingOrder = sectionOrder
                        }
                        owner.addChild(node)
                        result.picking[node.id] = handle
                    }
                    if let low = binding.low, box.min.y < low, item.primitive.primitiveType == .triangle {
                        let normal = SIMD3(matrix.columns.0.y, matrix.columns.1.y, matrix.columns.2.y)
                        let limit = low - matrix.columns.3.y
                        if let base = source.section(normal: normal, limit: limit, capped: true) {
                            add(base, to: result.group)
                        }
                        if let top = source.section(normal: -normal, limit: -limit) { add(top, to: parent) }
                    } else {
                        add(source, to: parent)
                    }
                    continue
                }
            }
            let node = SceneGraph.Node(transform: .init(storing: matrix))
            #if MAQUETTE_PROFILE
            precondition(mesh.bounds == item.primitive.bounds)
            #endif
            let material = PBRSceneMaterial(finish)
            if finish.isBlended || section != nil {
                // One global glass list at zero. Crossings alone use the
                // ordinary graph renderer; no second copy in the stage draw.
                var drawMesh = section ?? surfaceMesh
                if finish.isBlended, item.material.uniforms.alphaMode == .opaque {
                    drawMesh.vertexDescriptor.attributes.removeAll { $0.semantic == .color(0) }
                }
                node.content = .mesh(drawMesh, material: material)
                if let section, !finish.isBlended {
                    if sectionVertices + section.vertexCount > BuildingScene.vertexBudget {
                        sectionOrder += 1
                        sectionVertices = 0
                    }
                    sectionVertices += section.vertexCount
                    node.renderingOrder = sectionOrder
                } else {
                    node.renderingOrder = 0
                }
            } else {
                node.renderingOrder = order
                opaque.append((node, mesh, material, item.primitive, item.nodeIndex))
                builder.addInstance(item.primitive, material: finish, node: item.nodeIndex,
                                    instanceMatrix: item.instanceMatrix)
            }
            owner.addChild(node)
            result.picking[node.id] = handle
        }
        // A cached site snapshot may serve more than one cut. Compute the
        // conservative per-floor lists once, after season and layer exclusions.
        var slots: [Int: Int] = [:]
        if !blockers.isEmpty, let cutaway {
            var possible = Set<String>()
            for level in cutaway.levels {
                let candidates = level.candidates(blockers)
                result.candidates[level.floor] = candidates
                possible.formUnion(candidates.keys)
            }
            var groupSlots: [String: Int] = [:]
            for (index, group) in siteGroups where possible.contains(group) {
                let slot = groupSlots[group] ?? (groupSlots.count + 1)
                groupSlots[group] = slot
                slots[index] = slot
            }
        }
        if !opaque.isEmpty {
            let unchanged = opaque.count == original.opaqueInstances.count
                && original.blendedInstances.isEmpty && edit.offsets.isEmpty && edit.transforms.isEmpty
                && edit.highlight == nil && edit.translucent.isEmpty
            let model = unchanged ? original : try builder.build()
            let resident = ResidentStage(model: model, order: order, slots: slots)
            var represented = Set<Int>()
            for (node, mesh, material, primitive, index) in opaque {
                let slot = slots[index] ?? 0
                if !represented.insert(slot).inserted { node.categoryBitMask = 2 }
                let surface = ResidentSurface(stage: resident, slot: slot, material: material)
                node.content = .mesh(mesh, material: surface)
                if slot != 0, let group = siteGroups[index] {
                    let full = result.expanded[primitive.key] ?? current?.expanded[primitive.key]
                        ?? Self.graphMesh(primitive, full: true)
                    result.expanded[primitive.key] = full
                    result.proxies[group, default: []].append(
                        FadeProxy(node: node, resident: surface, compact: mesh, full: full, mask: node.categoryBitMask))
                }
            }
        }
        return result
    }

    func publish(_ snapshot: Snapshot) {
        // Keep one alternate membership per changing stage. Meshes and textures
        // are shared; whole-stage visibility never needs a second snapshot.
        if previous?.group === snapshot.group {
            current?.group.isVisible = false
            snapshot.group.isVisible = true
            previous = current
        } else {
            previous?.group.removeFromParent()
            if let current, changesSection(from: current.floor, to: snapshot.floor),
               matches(current, snapshot.edit, snapshot.season) {
                current.group.isVisible = false
                previous = current
            } else {
                current?.group.removeFromParent()
                previous = nil
            }
            root.addChild(snapshot.group)
        }
        current = snapshot
    }
}
