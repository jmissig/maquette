import CoreGraphics
import Foundation
import GeometryLite3D
import Metal
import MetalSprocketsGLTF
import MetalSprocketsLighting
import Observation
import SceneSprockets
import SceneSprocketsPBR
import SwiftGLTF
import SwiftMesh
import simd

@Observable final class BuildingScene {
    let demand = FrameDemand()
    private(set) var revision: UInt64 = 0

    // Mutate only at structural boundaries, never on a timing callback.
    private func invalidate() {
        revision &+= 1
        demand.invalidate()
    }

    let graph: SceneGraph
    let sampleCount = MTLCreateSystemDefaultDevice()?.supportsTextureSampleCount(4) == true ? 4 : 1
    let camera: SceneGraph.Node
    private let sun: SceneGraph.Node
    let solar: Building.SolarTable?
    private(set) var sunlight = Sunlight()
    private(set) var lightingError: String?
    private var hasDirectLight = false
    @ObservationIgnored private var editingTime = false
    private var previewingTime = false

    func editTime(_ editing: Bool) {
        editingTime = editing
        guard !editing, previewingTime else { return }
        demand.flushPreview()
        previewingTime = false
        updateQuality()
    }

    func setSunlight(_ next: Sunlight) {
        guard next != sunlight else { return }
        if next.mode != sunlight.mode { editTime(false) }
        lightingError = nil
        if next.mode.season != sunlight.mode.season {
            do {
                try update(edits, floor: selectedFloor, season: next.mode.season)
            } catch {
                lightingError = error.localizedDescription
                return
            }
        }
        sunlight = next
        if editingTime {
            // The clock tracks every minute. Only touch the graph once per frame.
            if !previewingTime {
                previewingTime = true
                updateQuality()
            }
            demand.previewOnNextFrame { [weak self] in self?.applySunlight() }
        } else {
            applySunlight()
        }
    }

    private func applySunlight() {
        let sample = sunlight.sample(solar)
        let direct = sample.intensity > 0
        if direct != hasDirectLight {
            hasDirectLight = direct
            if !moving, cutaway != nil { syncCut(on: selectedFloor) }
        }
        // Exposure dims baked/unlit landscape paint as well. Compensate the
        // two physical light sources so each still follows its own curve.
        graph.environment.exposure = sample.sky
        graph.environment.intensity = sample.fill / sample.sky
        sun.content = .light(.directional(color: [1, 0.91, 0.79], intensity: sample.intensity / sample.sky))
        setSun(direction: sample.direction)
        updateOcclusion()
    }

    func setBackdrop(dark: Bool) {
        if case .environment = graph.environment.background { return }
        let grey: Float = dark ? 0.034 : 0.81
        let color = SIMD4<Float>(grey, grey, grey, 1)
        if case let .color(current) = graph.environment.background, current == color { return }
        graph.environment.background = .color(color)
        invalidate()
    }

    private func updateOcclusion() {
        graph.environment.ambientOcclusion = previewing ? nil
            : .init(radius: 0.65, intensity: sunlight.mode == .overcast ? 0.6 : 1.15, sampleCount: 20)
        graph.environment.contactShadows = previewing || !hasDirectLight ? nil
            : .init(length: 0.45, thickness: 0.10, strength: 0.7)
    }

    func setSun(direction: SIMD3<Float>) {
        let length = simd_length(direction)
        guard length.isFinite, length > 0.0001 else { return }
        let ray = direction / length
        let up: SIMD3<Float> = abs(ray.y) > 0.999 ? [0, 0, 1] : [0, 1, 0]
        let x = simd_normalize(simd_cross(up, ray))
        sun.transform = .init(storing: simd_float4x4(
            SIMD4(x, 0), SIMD4(simd_cross(ray, x), 0), SIMD4(ray, 0), SIMD4(ray, 1)))
        invalidate()
    }

    private let house = SceneGraph.Node(label: "House")
    private(set) var initialCamera: OrbitCamera
    private let site = SceneGraph.Node(label: "Site")
    private var siteStages: [String: (info: Building.Stage, node: SceneGraph.Node)] = [:]
    var framing: OrbitCamera {
        didSet {
            if oldValue.mode != framing.mode { updateTerrain() }
            refreshCutaway()
        }
    }

    // Keep the miniature under an isometric section, but never put the
    // uphill grade between the camera and an elevation or eye-level cut.
    private func updateTerrain() {
        let cut = selectedFloor?.cutY != nil
        site.isVisible = framing.mode == .iso || (!cut && !framing.mode.flat)
        for stage in siteStages.values {
            // Only the default edge is a loading placeholder. Authored rules
            // are literal; the viewer never infers a footprint or floor list.
            if stage.info.id == "rim", stage.info.visibleOn == nil {
                stage.node.isVisible = !siteStages.values.contains { $0.info.id == "surround" && $0.info.includes(selectedFloor) }
            } else {
                stage.node.isVisible = stage.info.includes(selectedFloor)
            }
        }
    }

    func projection(for camera: OrbitCamera, in size: CGSize) -> SceneSprockets.Camera {
        var projection = camera.projection(in: size)
        if previewing { projection.categoryBitMask = ResidentStage.motionMask }
        return projection
    }

    private var previewing: Bool { moving || previewingTime }
    var lightingFrame: StaticShadows.Frame {
        shadows.frame(graph: graph, moving: previewing || !hasDirectLight, cut: cutMask)
    }
    private(set) var moving = false
    private let shadows: StaticShadows
    #if MAQUETTE_PROFILE
    var completedReplays: Int { shadows.completedReplays }
    #endif

    let cutaway: Cutaway?
    var cutawayViewport: CGSize = .zero {
        didSet { if oldValue != cutawayViewport { refreshCutaway() } }
    }
    var activeCut: Cutaway.Decision { edits.cut }

    #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
    var reviewOrdinaryFloor = false { didSet { refreshCutaway() } }
    #endif

    private func decision(on floor: Building.Floor?) -> Cutaway.Decision {
        #if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
        if reviewOrdinaryFloor { return .init() }
        #endif
        let size = cutawayViewport
        guard framing.mode == .iso, size.width > 0, size.height > 0, let ceiling = floor?.cutY,
              let level = cutaway?.levels.first(where: { $0.floor == floor?.id }) else { return .init() }
        let halfSpan = framing.halfHeight(in: size) * SIMD2(Float(size.width / size.height), 1)
        return level.decision(pose: framing.matrix, halfSpan: halfSpan, ceiling: ceiling,
                              previous: activeCut, blockers: siteBlockers)
    }

    @ObservationIgnored private var siteBlockers: [String: Cutaway.Blocker] = [:]

    // Site snapshots can be shared by several floors with different room layouts.
    private func collectBlockers(on floor: Building.Floor?) {
        siteBlockers.removeAll(keepingCapacity: true)
        guard let floor, floor.cutY != nil else { return }
        for stage in contents.values where stage.info.isoBlockers != nil && stage.info.includes(floor) {
            siteBlockers.merge(stage.blockers(on: floor.id)) { _, new in new }
        }
    }

    // Publish a value snapshot with the camera. In-flight frames must never
    // consult mutable graph nodes or the next frame's visibility.
    private(set) var cutMask: CutMask?

    private func publishCut(on floor: Building.Floor?) {
        let lowered = activeCut.loweredGroups
        // Only a stationary direct-light frame needs graph-level shadow
        // casters. Overcast keeps the same model even between gestures.
        if moving || !hasDirectLight, floor?.cutY != nil, cutaway != nil {
            var hidden = Set<SceneGraph.Node.ID>()
            for stage in contents.values { stage.collectHidden(lowered, into: &hidden) }
            cutMask = CutMask(hidden: hidden)
        } else {
            cutMask = nil
        }
    }

    private func syncCut(on floor: Building.Floor?) {
        publishCut(on: floor)
        let lowered = cutMask == nil ? activeCut.loweredGroups : []
        for stage in contents.values { stage.applyCut(lowered) }
    }

    private func refreshCutaway() {
        guard cutaway != nil, selectedFloor?.cutY != nil else { return }
        let next = decision(on: selectedFloor)
        guard next != activeCut else { return }
        let old = activeCut.loweredGroups, new = next.loweredGroups
        edits.cut = next
        // If fades return, animate only this delta. Floor swaps and newly
        // attached stages must start with the complete destination visibility.
        guard old != new else { return }
        if cutMask != nil {
            publishCut(on: selectedFloor)
        } else {
            for key in old.symmetricDifference(new) {
                for stage in contents.values { stage.setVisible(!new.contains(key), group: key) }
            }
        }
        demand.invalidate()
    }

    let floors: [Building.Floor]
    private(set) var selectedFloor: Building.Floor?
    private let section = FloorSection()

    // The site and room skins can occupy exactly the same surfaces. Keep
    // the exterior as a preview until a replacement is ready, never both.
    private var exterior: SceneGraph.Node?
    private var interior: SceneGraph.Node?

    private func usesInterior(on floor: Building.Floor?) -> Bool {
        floor?.cutY != nil && interior != nil
    }

    private func updateSkin() {
        let inside = usesInterior(on: selectedFloor)
        exterior?.isVisible = !inside
        interior?.isVisible = inside
    }

    private let fallback = SceneGraph.Node(label: "Sectionable meshes")
    private(set) var contents: [String: StageContents] = [:]
    private var edits = StageContents.Edit()
    private(set) var sectionError: String?

    // Resolve full-graph hits, not SceneView's motion-filtered hit list.
    func placement(for id: SceneGraph.Node.ID) -> Placement? {
        for stage in contents.values {
            if let handle = stage.picking[id] { return handle }
        }
        return nil
    }

    let choices: [Building.Choice]
    private(set) var selectedOptions: [String: String] = [:] // Non-default selections only.
    var choiceError: String?

    func selectChoice(_ id: String, option: String) throws {
        guard let choice = choices.first(where: { $0.id == id }),
              let selected = choice.options.first(where: { $0.id == option }),
              let previous = choice.options.first(where: { $0.id == (selectedOptions[id] ?? choice.default) })
        else { throw PackageIssue("Unknown model choice.") }
        guard previous.id != selected.id else { return }

        // Clear only this choice's old writes. Omitted parts revert to the
        // authored pose without disturbing another choice's visibility.
        var next = edits
        for part in previous.transforms.keys { next.transforms[part] = nil }
        next.hiddenParts.subtract(previous.hidden)
        for (part, transform) in selected.transforms { next.transforms[part] = transform }
        next.hiddenParts.formUnion(selected.hidden)
        try update(next, floor: selectedFloor, season: sunlight.mode.season)
        selectedOptions[id] = option == choice.default ? nil : option
    }

    // Use the actual displayed camera, including Gyro. A closer unassigned
    // surface blocks the tap; don't search through walls for a trigger.
    func activate(at point: CGPoint, in size: CGSize, camera: simd_float4x4) -> Bool {
        guard !choices.isEmpty, size.width > 0, size.height > 0 else { return false }
        let viewport = SIMD2(Float(size.width), Float(size.height))
        let projection = framing.projection(in: size).projection.projectionMatrix(aspectRatio: viewport.x / viewport.y)
        func world(_ depth: Float) -> SIMD3<Float> {
            SceneGraph.unprojectPoint([Float(point.x), Float(point.y), depth], viewSize: viewport,
                                      cameraMatrix: camera, projectionMatrix: projection)
        }
        guard let hit = graph.hitTest(segmentFrom: world(0), to: world(1)).first(where: {
            cutMask?.hidden.contains($0.node.id) != true
        }),
              let part = placement(for: hit.node.id)?.object?.id,
              let choice = choices.first(where: { $0.hits.contains(part) }),
              let option = choice.nextOption(after: selectedOptions[choice.id] ?? choice.default)
        else { return false }
        do { try selectChoice(choice.id, option: option) }
        catch { choiceError = error.localizedDescription }
        return true
    }

    func apply(_ edit: StageContents.Edit) throws {
        var next = edit
        next.cut = activeCut
        next.transforms = edits.transforms
        next.hiddenParts = edits.hiddenParts
        try update(next, floor: selectedFloor, season: sunlight.mode.season)
    }

    private func update(_ edit: StageContents.Edit, floor: Building.Floor?, season: Building.Season) throws {
        var pending: [(StageContents, StageContents.Snapshot)] = []
        let inactive = usesInterior(on: floor) ? "exterior" : "interior"
        for stage in contents.values {
            guard stage.label != inactive, stage.needsUpdate(edit, floor: floor, season: season) else { continue }
            pending.append((stage, try stage.prepare(edit, floor: floor, season: season)))
        }
        for (stage, snapshot) in pending { stage.publish(snapshot) }
        edits = edit
        if !pending.isEmpty || floor != selectedFloor {
            collectBlockers(on: floor)
            edits.cut = decision(on: floor)
            syncCut(on: floor)
            invalidate()
        }
    }

    func selectFloor(_ floor: Building.Floor) {
        sectionError = nil
        guard floor != selectedFloor, floors.contains(floor) else { return }
        do { try update(edits, floor: floor, season: sunlight.mode.season) } catch {
            sectionError = error.localizedDescription
            return
        }
        selectedFloor = floor
        updateSkin()
        section.apply(cutY: floor.cutY, to: fallback)
        updateTerrain()
        invalidate()
    }

    init(_ opening: Building.Opening, environment: LightingEnvironment, floors: [Building.Floor], hasSurround: Bool,
         solar: Building.SolarTable?, skybox: Skybox?, cutaway: Cutaway? = nil,
         choices: [Building.Choice] = []) throws {
        self.choices = choices
        self.cutaway = cutaway
        self.solar = solar
        self.floors = floors
        selectedFloor = floors.first
        let pbr = PBRMaterialRenderer(environment: environment, environmentIntensity: 0.62)
        shadows = StaticShadows(pbr: StablePBRRenderer(pbr, skybox: skybox), resident: ResidentRenderer(lighting: pbr))
        let pose = try opening.transform()
        let root = SceneGraph.Node(label: "Building")
        root.addChild(house)
        house.addChild(fallback)
        root.addChild(site)
        let initial = OrbitCamera(opening: pose, width: opening.width, height: opening.height,
                                  buildingCenter: .zero, frontYaw: opening.frontYaw ?? 0, hasSurround: hasSurround)
        initialCamera = initial
        framing = initial
        camera = .camera(.orthographic(halfHeight: opening.height / 2),
                         label: "Opening", transform: .init(storing: pose))
        root.addChild(camera)
        sun = .light(.directional(color: [1, 0.91, 0.79], intensity: 0), label: "Sun")
        root.addChild(sun)
        graph = SceneGraph(root: root)
        // SceneView configures its drawable and depth attachment before the render
        // thread consumes the next scene snapshot. Keep the same readable color
        // and private depth targets even when motion suspends the last effect.
        // Neutral settings schedule neither a color adjustment nor bloom.
        graph.postProcessing = .init()
        graph.environment.toneMapping = .pbrNeutral
        if skybox != nil {
            graph.environment.background = .environment()
        } else {
            setBackdrop(dark: false)
        }
        applySunlight()
    }

    // Retain the shadow map but skip caster submission while moving.
    // Keep direct sunlight, environment lighting, geometry and antialiasing.
    private func updateQuality() {
        invalidate()
        updateOcclusion()
    }

    @ObservationIgnored private var restoreLighting: Task<Void, Never>?

    @ObservationIgnored private var deadline = ContinuousClock.now

    func cameraMoved() {
        deadline = .now + .milliseconds(240)
        guard restoreLighting == nil else { return }
        moving = true
        if hasDirectLight, cutaway != nil, selectedFloor?.cutY != nil { syncCut(on: selectedFloor) }
        updateQuality()
        restoreLighting = Task { [weak self] in
            while let wake = self?.deadline, wake > .now {
                do { try await Task.sleep(until: wake, clock: .continuous) } catch { return }
            }
            guard let self else { return }
            self.restoreLighting = nil
            self.moving = false
            // Restore exact graph membership once for shadows and full shading.
            if self.hasDirectLight, self.cutMask != nil { self.syncCut(on: self.selectedFloor) }
            self.updateQuality()
        }
    }

    // SceneSprockets builds one PBR vertex array per rendering order. Limit
    // temporary packing storage while keeping each stage in traversal order.
    // Transparent surfaces stay at zero, after all opaque geometry.
    // A million 80-byte PBR vertices per batch keeps the temporary arrays
    // near 80 MB each without creating a batch for every draw. Never split a mesh.
    static let vertexBudget = 1_000_000
    private var opaqueOrder = Int.min / 2
    private var batchVertices = 0

    private func boundPackingScratch(in root: SceneGraph.Node, isPlantStage: Bool) {
        var pending = [root]
        while let node = pending.popLast() {
            pending.append(contentsOf: node.children.reversed())
            guard case let .mesh(mesh, materials, _, _) = node.content,
                  !materials.contains(where: { $0.isTransparent }) else { continue }
            if isPlantStage {
                node.renderingOrder = PlantBatch.order
                continue
            }
            if batchVertices + mesh.vertexCount > Self.vertexBudget {
                opaqueOrder += 1
                batchVertices = 0
            }
            node.renderingOrder = opaqueOrder
            batchVertices += mesh.vertexCount
        }
    }

    func attach(_ asset: GLTFAsset, stage info: Building.Stage) throws {
        let stage = info.id
        let node: SceneGraph.Node
        if let order = ResidentStage.order(for: stage), asset.container.document.supportsResidentGeometry,
           !asset.hasTransmission {
            // Each role reserves 256 orders, the document inventory limit.
            let ordinal = contents.values.count { $0.info.id == stage }
            let storage = try StageContents(asset.model, stage: info, order: order + ordinal)
            if info.isBuilding || info.isoBlockers != nil { storage.cutaway = cutaway }
            // While loading a deferred interior the complete roof is still
            // displayed. Its first snapshot should be the requested cut.
            if stage != "interior" || selectedFloor?.cutY != nil {
                storage.publish(try storage.prepare(edits, floor: selectedFloor, season: sunlight.mode.season))
            }
            contents[info.resourceID] = storage
            if info.isoBlockers != nil {
                collectBlockers(on: selectedFloor)
                refreshCutaway()
            }
            syncCut(on: selectedFloor)
            node = storage.root
        } else {
            guard info.objects?.isEmpty != false, info.isoBlockers == nil else { throw PackageIssue("Object tags require a static stage.") }
            node = try ModelFile.load(asset).node
            boundPackingScratch(in: node, isPlantStage: stage == "plants")
        }
        let building = info.isBuilding
        if building {
            if stage == "exterior" { exterior = node }
            if stage == "interior" { interior = node }
            updateSkin()
            if contents[info.resourceID] == nil {
                fallback.addChild(node)
                if let y = selectedFloor?.cutY { section.apply(cutY: y, to: fallback) }
            } else {
                house.addChild(node)
            }
        } else {
            site.addChild(node)
            siteStages[info.resourceID] = (info, node)
            updateTerrain()
        }
        invalidate()
        // Distant context must not change the depth of the orbit pivot.
        guard stage != "interior", building || stage == "ground" else { return }
        if let bounds = (building ? house : node).subtreeBounds {
            let center = (bounds.min + bounds.max) / 2
            initialCamera.refinePivot(center: center)
            framing.refinePivot(center: center)
        }
    }
}
