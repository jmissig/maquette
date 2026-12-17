#if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
import AppKit
import Metal
import MetalSprockets
import MetalSprocketsPBR
import QuartzCore
import SceneSprockets
import SceneSprocketsPBR
import simd

/// Draw the document through the same graph, camera and renderer as the viewer.
/// No window capture, desktop interaction or edits to the package are needed.
enum ReviewFrame {
    static let size = CGSize(width: 2560, height: 1440)

    // Tools/fixture-room.py has five placements of the same cube mesh.
    private static func checkRoom(_ scene: BuildingScene) throws {
        guard let stage = scene.contents["shared"], stage.handles.count == 5,
              Set(stage.original.opaqueInstances.map { $0.primitive.key }).count == 1 else {
            throw PackageIssue("Expected a resident room with shared geometry.")
        }
        func hit(_ x: Float, _ z: Float = 0) -> Placement? {
            let hits = scene.graph.hitTest(segmentFrom: [x, 5, z], to: [x, -5, z])
            return hits.first.flatMap { scene.placement(for: $0.node.id) }
        }
        precondition(hit(-6)?.object?.id == "cushion" && hit(-6)?.selection == .assembly("sofa"))
        precondition(hit(-3)?.selection == .assembly("sofa") && hit(6)?.object?.rooms == ["living"])
        var edit = StageContents.Edit()
        guard let floor = scene.floors.last, floor.cutY != nil else { throw PackageIssue("Expected entry floor.") }
        func side(_ y: Float, _ z: Float) -> Bool {
            !scene.graph.hitTest(segmentFrom: [-1.4, y, z], to: [1.4, y, z]).isEmpty
        }
        precondition(side(0.75, 0))
        scene.selectFloor(floor)
        precondition(side(0, 0) && !side(0.75, 0))
        precondition(hit(6) == nil)
        edit.offsets = [.object("chair-a"): [0, 0, 3], .assembly("sofa"): [0, 0, 3]]
        try scene.apply(edit)
        precondition(side(0, 3) && !side(0.75, 3))
        precondition(hit(0) == nil && hit(0, 3)?.selection == .object("chair-a") && hit(3)?.selection == .object("chair-b"))
        precondition(hit(-6, 3)?.selection == .assembly("sofa") && hit(-3, 3)?.selection == .assembly("sofa"))
        precondition(hit(6) == nil && scene.selectedFloor == floor)
        edit.hiddenLayers = ["furniture"]
        try scene.apply(edit)
        precondition(stage.picking.isEmpty)
        guard let roof = scene.floors.first else { throw PackageIssue("Missing roof.") }
        scene.selectFloor(roof)
        precondition(stage.picking.count == 1 && hit(-6) == nil && hit(6)?.selection == .object("lamp"))
        try scene.apply(.init())
        precondition(stage.picking.count == 5 && hit(0)?.selection == .object("chair-a"))
        print("Assembly, picking, shared mesh movement and visibility passed.")
    }

    static func runIfRequested() {
        let args = CommandLine.arguments
        guard args.count == 4, ["--check-room", "--render-site", "--render-views", "--profile-model", "--render-model", "--render-orbit", "--render-stages"].contains(args[1]) else { return }
        Task { @MainActor in
            do {
                let session = ModelSession(URL(fileURLWithPath: args[2]))
                let output = URL(fileURLWithPath: args[3])
                var preview: OrbitCamera?
                let start = ContinuousClock.now
                try await session.prepare { stage, scene in
                    print(stage.id, ContinuousClock.now - start, scene.graph.statistics.triangleCount,
                          "triangles,", FrameMeter.footprint() ?? 0, "bytes, peak", FrameMeter.footprint(peak: true) ?? 0)
                    guard args[1] == "--render-stages" else { return }
                    if let preview {
                        guard simd_almost_equal_elements(preview.matrix, scene.framing.matrix, 0.0001),
                              preview.zoom == scene.framing.zoom else { throw PackageIssue("Camera moved during load.") }
                    } else {
                        move(&scene.framing)
                        preview = scene.framing
                        try render(scene, to: output.deletingPathExtension().appendingPathExtension("first.png"))
                    }
                }
                guard let scene = session.scene else { throw PackageIssue("No scene loaded.") }
                if args[1] == "--check-room" {
                    try checkRoom(scene)
                    exit(0)
                }
                if args[1] == "--render-views" {
                    try views(scene, to: output)
                    exit(0)
                }
                if args[1] == "--profile-model" {
                    try await profile(scene, mode: args[3], opened: start)
                    exit(0)
                }
                if args[1] == "--render-site" { scene.framing.magnify(0.36) }
                if args[1] == "--render-orbit" { move(&scene.framing) }
                try render(scene, to: output)
                exit(0)
            } catch { print(error); exit(1) }
        }
    }

    private static func views(_ scene: BuildingScene, to output: URL) throws {
        let initialCount = scene.graph.statistics.triangleCount
        func capture(_ suffix: String) throws {
            let path = output.deletingPathExtension().appendingPathExtension(suffix + ".png")
            print(suffix, scene.graph.statistics.triangleCount, "triangles")
            try autoreleasepool { try render(scene, to: path) }
        }
        scene.framing.magnify(2)
        try capture("iso")
        scene.framing.mode = .perspective
        try capture("perspective")
        for face in [Elevation.front, .right, .back, .left] {
            scene.framing.mode = .elevation(face)
            try capture(face.rawValue.lowercased())
        }
        scene.framing.mode = .elevation(.overhead)
        for (i, floor) in scene.floors.enumerated() {
            scene.selectFloor(floor)
            try capture("floor-\(i)")
        }
        if let first = scene.floors.first {
            scene.selectFloor(first)
            scene.framing.mode = .iso
            guard scene.graph.statistics.triangleCount == initialCount else {
                throw PackageIssue("Floor reset lost geometry.")
            }
            try capture("restored")
        }
    }

    private static func profile(_ scene: BuildingScene, mode: String, opened: ContinuousClock.Instant) async throws {
        guard ["full", "motion", "spin"].contains(mode) else {
            throw PackageIssue("Expected full, motion or spin.")
        }
        let renderer = try OffscreenRenderer(size: size, colorUsage: Shadows.requiredColorUsage,
                                             depthUsage: Shadows.requiredDepthUsage)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let printPoses = ProcessInfo.processInfo.environment["MAQUETTE_PRINT_POSES"] == "1"
        print("mode", mode, "samples", scene.sampleCount)
        let resident = scene.graph.presentation().meshes.filter { $0.material is ResidentSurface }
        for entries in Dictionary(grouping: resident, by: { $0.renderingOrder }).values {
            guard let surface = entries.first?.material as? ResidentSurface,
                  entries.count == surface.stage.model.opaqueInstances.count,
                  entries.filter({ $0.categoryBitMask & ResidentStage.motionMask != 0 }).count == 1 else {
                throw PackageIssue("Expected one motion draw owner and all resting casters per stage.")
            }
        }
        let paths = [("start", 1.5), ("wide", 1.5), ("close", 6.0),
                     ("reset", 1.5), ("repeat", 6.0), ("idle", 1.5)]
        for (phase, zoom) in paths {
            var camera = scene.initialCamera
            camera.reframe(from: center, to: center, factor: zoom, in: size)
            var gpu: [Double] = []
            var wall: [Double] = []
            var build: [Double] = []
            var update: [Double] = []
            var setup: [Double] = []
            var encode: [Double] = []
            let rotating = phase != "idle" && phase != "start"
            let steps = rotating && mode == "spin" ? 90 : 24
            if mode == "spin" { camera.orbit(yawBy: 0, tiltBy: -Float(zoom) / 20) }
            let moving = rotating && mode != "full"
            if phase == "idle" && mode != "full" {
                try await Task.sleep(for: .milliseconds(350))
            }
            for index in 0..<steps {
                if moving { scene.cameraMoved() }
                guard (scene.graph.environment.ambientOcclusion == nil) == moving,
                      (scene.graph.environment.contactShadows == nil) == moving,
                      (scene.activeShadows == nil) == moving else {
                    throw PackageIssue("Lighting did not follow camera motion.")
                }
                let mask = scene.projection(for: camera, in: size).categoryBitMask
                precondition(mask == (moving ? ResidentStage.motionMask : UInt.max))
                if rotating {
                    camera.orbit(yawBy: mode == "spin" ? 2 * .pi / Float(steps) : 0.015, tiltBy: 0)
                }
                if printPoses && (phase == "wide" || phase == "close") {
                    let view = camera.viewMatrix(in: size)
                    print("pose", phase, [camera.halfHeight(in: size)] + (0..<4).flatMap { c in (0..<4).map { r in view[c][r] } })
                }
                let start = CACurrentMediaTime()
                let elapsed = try autoreleasepool {
                    let element = SceneGraphElement(sceneGraph: scene.graph, camera: scene.camera,
                        cameraMatrix: camera.viewMatrix(in: size), aspectRatio: Float(size.width / size.height),
                        renderers: scene.renderers, cameraOverride: scene.projection(for: camera, in: size),
                        shadows: scene.activeShadows, sampleCount: scene.sampleCount)
                    let built = CACurrentMediaTime()
                    let frame = try renderer.render(element)
                    return (built - start, frame.gpuTime, frame.cpuPhaseTimings)
                }
                if index >= 4 {
                    wall.append((CACurrentMediaTime() - start) * 1000)
                    build.append(elapsed.0 * 1000)
                    if let duration = elapsed.1 { gpu.append(duration * 1000) }
                    if let timing = elapsed.2 {
                        update.append(timing.update * 1000)
                        setup.append(timing.setup * 1000)
                        encode.append(timing.workload * 1000)
                    }
                } else if index == 0 && phase == "start" {
                    print("first frame (opening stages, offscreen)", ContinuousClock.now - opened, "peak", FrameMeter.footprint(peak: true) ?? 0)
                }
                await Task.yield()
            }
            func summary(_ series: [Double]) -> String {
                let values = series.sorted()
                guard !values.isEmpty else { return "n/a" }
                let tail = Int(ceil(Double(values.count) * 0.95)) - 1
                return [values[values.count / 2], values[tail]].map { String(($0 * 100).rounded() / 100) }.joined(separator: "/")
            }
            print(phase, "median ms/p95", summary(wall), "gpu", summary(gpu),
                  "build", summary(build), "update", summary(update), "setup", summary(setup), "encode", summary(encode),
                  "MiB", (FrameMeter.footprint() ?? 0) >> 20, "Metal MiB", renderer.device.currentAllocatedSize >> 20)
        }
    }

    private static func move(_ camera: inout OrbitCamera) {
        camera.drag(CGSize(width: -size.width / 3, height: size.height / 10), in: size)
        camera.reframe(from: CGPoint(x: 1280, y: 720), to: CGPoint(x: 1200, y: 770),
                       factor: 1.45, in: size)
    }

    private static func render(_ scene: BuildingScene, to output: URL) throws {
        let renderer = try OffscreenRenderer(size: size, colorUsage: Shadows.requiredColorUsage,
                                             depthUsage: Shadows.requiredDepthUsage)
        let element = SceneGraphElement(sceneGraph: scene.graph, camera: scene.camera,
            cameraMatrix: scene.framing.viewMatrix(in: size), aspectRatio: Float(size.width / size.height),
            renderers: scene.renderers, cameraOverride: scene.projection(for: scene.framing, in: size),
            shadows: scene.activeShadows, sampleCount: scene.sampleCount)
        let image = try renderer.render(element).cgImage
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw PackageIssue("Could not encode the review image.")
        }
        try data.write(to: output, options: .withoutOverwriting)
    }
}
#endif
