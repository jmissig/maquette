#if os(macOS) && (DEBUG || MAQUETTE_PROFILE)
import AppKit
import GeometryLite3D
import SwiftUI
import SwiftMesh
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
    static let size: CGSize = {
        if ProcessInfo.processInfo.environment["MAQUETTE_MOVIE"] == "1" { return CGSize(width: 960, height: 540) }
        let scale = ProcessInfo.processInfo.environment["MAQUETTE_HALF"] == "1" ? 0.5 : 1.0
        return CGSize(width: 2560 * scale, height: 1440 * scale)
    }()

    static func samples(_ scene: BuildingScene) -> Int {
        guard let raw = ProcessInfo.processInfo.environment["MAQUETTE_SAMPLES"],
              let count = Int(raw), [1, 2, 4].contains(count),
              MTLCreateSystemDefaultDevice()?.supportsTextureSampleCount(count) == true else { return scene.sampleCount }
        return count
    }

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
        var style = StageContents.Edit()
        style.highlight = .assembly("sofa")
        try scene.apply(style)
        guard let surface = scene.graph.presentation().meshes.first?.material as? ResidentSurface else {
            throw PackageIssue("Expected highlighted resident geometry.")
        }
        let selected = surface.stage.model.opaqueInstances.filter { $0.material.uniforms.emissiveFactor.x == 0.3 }
        precondition(selected.count == 2 && selected[0].material === selected[1].material)
        let original = selected[0].material
        var zeroAlpha = original.uniforms
        zeroAlpha.baseColorFactor.w = 0
        zeroAlpha.baseColor.enabled = 1
        let ghost = StageContents.ghost(original.with(uniforms: zeroAlpha))
        precondition(ghost.isBlended && ghost.uniforms.baseColorFactor.w == 0.35 && ghost.uniforms.baseColor.enabled == 0)
        style.translucent = [.object("chair-b")]
        try scene.apply(style)
        let glass = scene.graph.presentation().meshes.filter { $0.isTransparent }
        precondition(glass.count == 1 && glass.first?.renderingOrder == 0)
        style.hiddenRooms = ["living"]
        try scene.apply(style)
        precondition(stage.picking.isEmpty)
        try scene.apply(.init())
        precondition(scene.graph.presentation().meshes.allSatisfy { !$0.isTransparent })
        print("Assembly, picking, shared mesh movement, visibility and pass changes passed.")
    }

    // Exercise the same hit and publication paths as the live bed tap.
    private static func checkChoices(_ scene: BuildingScene, output: URL) throws {
        let layout = "bedroom.layout"
        let start = scene.framing.savedPose
        func hit(_ x: Float, _ z: Float) -> String? {
            let hit = scene.graph.hitTest(segmentFrom: [x, 4, z], to: [x, -1, z]).first
            return hit.flatMap { scene.placement(for: $0.node.id)?.object?.id }
        }
        func tap(_ position: SIMD3<Float>) -> Bool {
            let camera = scene.framing.viewMatrix(in: size)
            let point = project(position, scene: scene, size: size)
            return scene.activate(at: point, in: size, camera: camera)
        }
        guard hit(-1.55, -0.68) == "quilt", hit(-2.98, -1.73) == "shade",
              let floor = scene.floors.last, let roof = scene.floors.first else {
            throw PackageIssue("Expected the synthetic bedroom.")
        }
        try render(scene, to: output.appendingPathExtension("original.png"))
        precondition(tap([-1.55, 0.73, -0.68]))
        precondition(hit(-1.55, -0.68) != "quilt" && hit(1.48, 0) == "quilt" && hit(2.53, -1.43) == "shade")
        let revision = scene.revision
        try scene.selectChoice(layout, option: "side")
        precondition(scene.revision == revision)
        try render(scene, to: output.appendingPathExtension("side.png"))
        try scene.selectChoice("lamp.shade", option: "off")
        precondition(hit(2.53, -1.43) == "base")
        scene.selectFloor(floor)
        precondition(hit(1.48, 0) == "quilt" && hit(2.53, -1.43) == "base")
        scene.selectFloor(roof)
        precondition(tap([1.48, 0.73, 0]))
        // Center moves only the bed. The table returns to its authored
        // position while the independent lamp choice remains active.
        precondition(hit(0.55, -0.68) == "quilt" && hit(1.9, 0) != "quilt")
        precondition(hit(-2.98, -1.73) == "base" && scene.selectedOptions[layout] == "center")
        try render(scene, to: output.appendingPathExtension("center.png"))
        precondition(tap([0.55, 0.73, -0.68]))
        precondition(hit(-2.98, -1.73) == "base" && scene.selectedOptions == ["lamp.shade": "off"])
        try scene.selectChoice("lamp.shade", option: "on")
        for mode in [CameraMode.elevation(.overhead), .perspective] {
            scene.framing.mode = mode
            let before = scene.framing.savedPose
            precondition(tap([-1.55, 0.73, -0.68]) && tap([1.48, 0.73, 0]))
            precondition(tap([0.55, 0.73, -0.68]))
            precondition(scene.selectedOptions.isEmpty && scene.framing.savedPose == before)
        }
        scene.framing.mode = .iso
        precondition(scene.framing.savedPose == start && hit(-2.98, -1.73) == "shade")
        try render(scene, to: output.appendingPathExtension("restored.png"))
        print("Layout, visibility, floor, picking, camera and restoration passed.")
    }

    private static func project(_ position: SIMD3<Float>, scene: BuildingScene, size: CGSize) -> CGPoint {
        let viewport = SIMD2(Float(size.width), Float(size.height))
        let point = SceneGraph.projectPoint(position, viewSize: viewport, cameraMatrix: scene.framing.viewMatrix(in: size),
            projectionMatrix: scene.framing.projection(in: size).projection.projectionMatrix(aspectRatio: viewport.x / viewport.y))
        return CGPoint(x: CGFloat(point.x), y: CGFloat(point.y))
    }

    private static func checkDemand(_ scene: BuildingScene) throws {
        let demand = scene.demand
        precondition(!demand.settled)
        demand.sceneView(didApplyConstraintsAtTime: 0)
        precondition(!demand.settled)
        demand.invalidate()
        demand.sceneView(didApplyConstraintsAtTime: 1)
        precondition(!demand.settled)
        demand.sceneView(didApplyConstraintsAtTime: 2)
        precondition(demand.settled)
        demand.sceneView(didApplyConstraintsAtTime: 3)
        precondition(demand.settled)
    }

    private static func checkKeyboard(_ window: NSWindow, scene: BuildingScene, session: ModelSession) async throws {
        func send(_ type: NSEvent.EventType, _ letter: String, _ code: UInt16) throws {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false,
                keyCode: code) else { throw PackageIssue("Could not create key event.") }
            window.sendEvent(event)
        }
        session.changeMode(.perspective)
        try await Task.sleep(for: .milliseconds(250))
        let start = scene.framing.target
        let axes = scene.framing.matrix.columns
        try send(.keyDown, "w", 13)
        try await Task.sleep(for: .milliseconds(300))
        let forward = scene.framing.target - start
        guard simd_length(forward) > 0.01, abs(forward.y) < 0.0001,
              simd_dot(SIMD4(forward, 0), axes.2) < 0 else {
            throw PackageIssue("W did not move the viewer forward.")
        }
        try send(.keyDown, "d", 2)
        try send(.keyUp, "w", 13)
        let turn = scene.framing.target
        try await Task.sleep(for: .milliseconds(200))
        try send(.keyUp, "d", 2)
        let end = scene.framing.target
        try await Task.sleep(for: .milliseconds(150))
        guard simd_dot(SIMD4(end - turn, 0), axes.0) > 0.01,
              scene.framing.target == end, scene.demand.walk == nil else {
            throw PackageIssue("Strafe or key release failed.")
        }
        try send(.keyDown, "e", 14)
        try await Task.sleep(for: .milliseconds(200))
        let raised = scene.framing.target
        guard raised.y > end.y + 0.01 else { throw PackageIssue("E did not raise the camera.") }
        try send(.keyDown, "q", 12)
        guard scene.demand.walk == nil else { throw PackageIssue("Q and E did not cancel.") }
        try send(.keyUp, "e", 14)
        try await Task.sleep(for: .milliseconds(200))
        try send(.keyUp, "q", 12)
        guard scene.framing.target.y < raised.y - 0.01, scene.demand.walk == nil else {
            throw PackageIssue("Q did not lower the camera or stop on release.")
        }
        try send(.keyDown, "s", 1)
        guard scene.demand.walk != nil else { throw PackageIssue("S did not start walking.") }
        session.changeMode(.iso)
        try send(.keyUp, "s", 1)
        try send(.keyDown, "a", 0)
        guard scene.demand.walk == nil else { throw PackageIssue("Walking continued in Iso.") }
        try send(.keyUp, "a", 0)
        print("Live Perspective keyboard movement, release and Iso stop passed.")
    }

    private static func checkWindow(_ scene: BuildingScene, session: ModelSession) async throws {
        let keyboard = CommandLine.arguments.last == "keyboard"
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 440),
                              styleMask: keyboard ? [.titled] : [.borderless], backing: .buffered, defer: false)
        let surface = ModelSurface(scene: scene, session: session, showDebug: true)
            .environment(\.scenePhase, .active)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSHostingView(rootView: surface)
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        func settled(after before: Int) async throws -> Int {
            for _ in 0..<50 {
                try await Task.sleep(for: .milliseconds(100))
                let count = scene.demand.frames
                if scene.demand.settled, !scene.moving, count > before {
                    try await Task.sleep(for: .milliseconds(650))
                    if count == scene.demand.frames { return count }
                }
            }
            throw PackageIssue("View did not settle: \(scene.demand.frames) frames after \(before).")
        }
        func checkDrawable() throws {
            func findLayer(in view: NSView) -> CAMetalLayer? {
                if let layer = view.layer as? CAMetalLayer { return layer }
                for child in view.subviews {
                    if let layer = findLayer(in: child) { return layer }
                }
                return nil
            }
            guard let content = window.contentView, let layer = findLayer(in: content),
                  layer.pixelFormat == .bgra8Unorm_srgb, !layer.framebufferOnly else {
                throw PackageIssue("Expected a readable sRGB drawable on the live viewer.")
            }
        }
        if ProcessInfo.processInfo.environment["MAQUETTE_REQUIRE_CACHE"] == "1" {
            scene.setSunlight(Sunlight(mode: .summer))
        }
        var initial = try await settled(after: 0)
        if keyboard {
            window.makeKeyAndOrderFront(nil)
            try await checkKeyboard(window, scene: scene, session: session)
            return
        }
        if scene.choices.contains(where: { $0.id == "bedroom.layout" }) {
            func surface(in view: NSView) -> CameraInput.Surface? {
                if let input = view as? CameraInput.Surface { return input }
                for child in view.subviews {
                    if let input = surface(in: child) { return input }
                }
                return nil
            }
            let before = scene.framing.savedPose
            let clicks: [(SIMD3<Float>, String?)] = [
                ([-1.55, 0.73, -0.68], "side"), ([1.48, 0.73, 0], "center"), ([0.55, 0.73, -0.68], nil)
            ]
            for (position, expected) in clicks {
                guard let content = window.contentView, let input = surface(in: content) else {
                    throw PackageIssue("Missing camera input surface.")
                }
                let point = project(position, scene: scene, size: input.bounds.size)
                let location = input.convert(point, to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else {
                        throw PackageIssue("Could not create click.")
                    }
                    window.sendEvent(event)
                }
                guard scene.selectedOptions["bedroom.layout"] == expected,
                      scene.framing.savedPose == before else { throw PackageIssue("Bed click failed.") }
                initial = try await settled(after: initial)
            }
            print("Live bed clicks: window → side → center → window passed.")
        }
        if !session.locations.isEmpty, let floor = scene.selectedFloor {
            let before = scene.framing.savedPose
            session.enterLocations()
            for (index, location) in session.locations.enumerated() {
                let previous = scene.framing
                let exterior = scene.selectedFloor?.cutY == nil
                if index > 0 { session.selectLocation(location) }
                let shouldFly = index > 0 && exterior && session.displayedFloor?.cutY == nil
                    && !previous.looksInPlace && location.navigation != .look
                guard (scene.demand.advanceCamera != nil) == shouldFly else {
                    throw PackageIssue("Unexpected camera transition for this floor.")
                }
                if shouldFly {
                    guard scene.framing.savedPose == previous.savedPose else {
                        throw PackageIssue("Camera jumped before the first frame.")
                    }
                    for _ in 0..<100 where scene.framing.savedPose == previous.savedPose {
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    guard scene.framing.savedPose != previous.savedPose, scene.demand.advanceCamera != nil else {
                        throw PackageIssue("Missing intermediate camera frame.")
                    }
                    session.stopFlight()
                    let interrupted = scene.framing.savedPose
                    try await Task.sleep(for: .milliseconds(100))
                    guard scene.framing.savedPose == interrupted else {
                        throw PackageIssue("Camera kept moving after cancellation.")
                    }
                    session.selectLocation(location)
                    session.selectLocation(location, reduceMotion: true)
                    guard scene.demand.advanceCamera == nil else { throw PackageIssue("Reduce Motion animated.") }
                    session.selectLocation(session.locations[index - 1], reduceMotion: true)
                    session.selectLocation(location)
                    print("Checked exterior motion, interruption, retargeting and Reduce Motion")
                }
                for _ in 0..<500 where session.floorRequest != nil {
                    try await Task.sleep(for: .milliseconds(20))
                }
                initial = try await settled(after: initial)
                let view = scene.framing.viewMatrix(in: window.frame.size)
                guard scene.demand.advanceCamera == nil, session.location?.id == location.id,
                      scene.selectedFloor?.id == (location.floor ?? scene.floors.first?.id),
                      simd_distance(view.columns.3, SIMD4(location.eye, 1)) < 0.001,
                      scene.framing.looksInPlace == (location.navigation == .look),
                      scene.framing.verticalFOV == (location.verticalFOV ?? 60)
                else { throw PackageIssue("Saved camera did not match the package.") }
                if scene.framing.looksInPlace {
                    let lens = scene.framing.lensFOV
                    scene.framing.drag(CGSize(width: 80, height: 12), in: window.frame.size)
                    scene.framing.magnify(1.5)
                    initial = try await settled(after: initial)
                    let turned = scene.framing.viewMatrix(in: window.frame.size)
                    guard turned.columns.3 == view.columns.3, turned.columns.2 != view.columns.2,
                          scene.framing.lensFOV <= lens else { throw PackageIssue("Fixed-eye camera drifted.") }
                    print("Checked fixed eye and lens", lens, scene.framing.lensFOV)
                }
            }
            session.selectFloor(floor)
            initial = try await settled(after: initial)
            guard session.location == nil, scene.framing.savedPose == before else {
                throw PackageIssue("Leaving saved cameras lost the original framing.")
            }
            print("Checked saved locations and return", session.locations.count)
        }
        if case let .color(light) = scene.graph.environment.background {
            window.appearance = NSAppearance(named: .darkAqua)
            initial = try await settled(after: initial)
            guard case let .color(dark) = scene.graph.environment.background,
                  dark.x < light.x, dark.x == dark.y, dark.y == dark.z else {
                throw PackageIssue("Backdrop did not follow Dark Mode.")
            }
            window.appearance = NSAppearance(named: .aqua)
            initial = try await settled(after: initial)
            guard case let .color(restored) = scene.graph.environment.background, restored == light else {
                throw PackageIssue("Backdrop did not return to Light Mode.")
            }
        }
        try checkDrawable()
        #if MAQUETTE_PROFILE
        let beforeOrbit = scene.completedReplays
        #endif
        // Catch drawable reconfiguration while shadows and AO are suspended.
        var motionStart: Int?
        for _ in 0..<100 {
            scene.framing.turnModel(clockwise: 0.01)
            try await Task.sleep(for: .milliseconds(40))
            guard scene.moving else { continue }
            try checkDrawable()
            if let motionStart {
                if scene.demand.frames >= motionStart + 3 { break }
            } else {
                motionStart = scene.demand.frames
            }
        }
        guard let motionStart, scene.demand.frames >= motionStart + 3 else {
            throw PackageIssue("Live viewer did not draw continuously during orbit.")
        }
        let rotated = try await settled(after: scene.demand.frames)
        try checkDrawable()
        #if MAQUETTE_PROFILE
        print("Shadow replays before/after orbit", beforeOrbit, scene.completedReplays)
        if ProcessInfo.processInfo.environment["MAQUETTE_REQUIRE_CACHE"] == "1",
           scene.completedReplays <= beforeOrbit { throw PackageIssue("Orbit didn't reuse the shadow map.") }
        #endif
        window.setContentSize(CGSize(width: 660, height: 480))
        let resized = try await settled(after: rotated)
        print("Settled frame counts", initial, rotated, resized)
        scene.setSun(direction: [0, 1, 0])
        let relit = try await settled(after: resized)
        print("Lighting settled", relit)
        var light = Sunlight()
        light.mode = .summer
        scene.setSunlight(light)
        scene.editTime(true)
        light.fraction = 0.45
        scene.setSunlight(light)
        let queued = scene.revision
        for i in 1...15 {
            light.fraction = 0.45 + Double(i) / 200
            scene.setSunlight(light)
        }
        guard scene.revision == queued, scene.sunlight == light, scene.lightingFrame.shadows == nil else {
            throw PackageIssue("Time preview did not coalesce.")
        }
        let preview = try await settled(after: relit)
        guard scene.revision == queued + 1, scene.lightingFrame.shadows == nil else {
            throw PackageIssue("Expected one preview step while holding the slider.")
        }
        try checkDrawable()
        scene.cameraMoved()
        light.fraction = 0.5
        scene.setSunlight(light)
        scene.editTime(false)
        guard scene.moving, scene.lightingFrame.shadows == nil else {
            throw PackageIssue("Slider release interrupted camera motion.")
        }
        let released = try await settled(after: preview)
        guard scene.sunlight == light, (scene.lightingFrame.shadows != nil) == (light.sample(scene.solar).intensity > 0),
              scene.projection(for: scene.framing, in: size).categoryBitMask == UInt.max else {
            throw PackageIssue("Time slider failed to restore lighting.")
        }
        print("Time preview and release settled", preview, released)
        scene.setSunlight(Sunlight())
        if let floor = scene.floors.last {
            session.selectFloor(floor)
            for _ in 0..<500 where session.floorRequest != nil {
                try await Task.sleep(for: .milliseconds(20))
            }
            guard session.floorRequest == nil, session.floorFailure == nil, scene.selectedFloor == floor else {
                throw PackageIssue("Live floor request did not complete.")
            }
            print("Floor settled", try await settled(after: released), "interior imports", session.importCount)
            if let roof = scene.floors.first, roof != floor {
                let cutIDs = scene.contents.mapValues { Set($0.picking.keys) }
                let imports = session.importCount
                let camera = scene.framing.matrix
                let before = scene.demand.frames
                for next in [roof, floor, roof, floor, roof, floor, roof, floor] {
                    let start = ContinuousClock.now
                    session.selectFloor(next)
                    print("Floor selection", next.id, ContinuousClock.now - start)
                    guard scene.selectedFloor == next, session.floorRequest == nil,
                          session.importCount == imports, scene.framing.matrix == camera, !scene.moving,
                          next != floor || cutIDs.allSatisfy({ key, ids in
                              scene.contents[key].map { Set($0.picking.keys) == ids } == true
                          }) else { throw PackageIssue("Floor toggle lost the camera or rebuilt the cut.") }
                    try await Task.sleep(for: .milliseconds(140))
                }
                print("Repeated floors settled", try await settled(after: before))
                try checkDrawable()
            }
        }
    }

    // Tools/fixture.py: site cube at 0, shared at -3, room at +3.
    private static func checkFloors(_ url: URL) async throws {
        let session = ModelSession(url)
        try await session.prepare { stage, scene in
            if stage.id == "exterior" {
                guard scene.floors.count >= 3 else { throw PackageIssue("Expected at least two cuts.") }
                session.selectFloor(scene.floors[2])
                session.selectFloor(scene.floors[1])
                precondition(session.displayedFloor == scene.floors[1] && session.floorRequest == nil)
            }
        }
        guard let scene = session.scene, let request = session.floorRequest else {
            throw PackageIssue("Early floor selection lost.")
        }
        let roof = scene.floors[0], upper = scene.floors[1], lower = scene.floors[2]
        func checkSkin(inside: Bool) {
            func hit(_ x: Float) -> Bool {
                !scene.graph.hitTest(segmentFrom: [x, 5, 0], to: [x, -5, 0]).isEmpty
            }
            precondition(hit(-3) && hit(0) != inside && hit(3) == inside)
        }
        precondition(scene.selectedFloor == roof && session.displayedFloor == upper)
        let outside = scene.contents["exterior"]?.picking.keys
        let original = scene.graph.revision
        checkSkin(inside: false)
        session.failInteriorForTest = true
        await session.fulfillFloorRequest(request)
        precondition(session.floorFailure != nil && session.floorRequest == nil)
        precondition(session.displayedFloor == roof && scene.graph.revision == original)
        checkSkin(inside: false)
        session.failInteriorForTest = false
        session.retryFloor()
        guard let retry = session.floorRequest else { throw PackageIssue("Missing retry.") }
        session.holdInteriorForTest = true
        defer { session.holdInteriorForTest = false }
        func start(_ token: UUID) async throws -> Task<Void, Never> {
            let task = Task { await session.fulfillFloorRequest(token) }
            for _ in 0..<500 where session.waiterCount == 0 {
                try await Task.sleep(for: .milliseconds(2))
            }
            guard session.waiterCount == 1 else { throw PackageIssue("Missing interior waiter.") }
            return task
        }
        let cancelled = try await start(retry)
        session.selectFloor(roof)
        cancelled.cancel()
        await cancelled.value
        precondition(session.floorFailure == nil && session.waiterCount == 0 && session.floorRequest == nil)
        checkSkin(inside: false)
        session.selectFloor(upper)
        guard let next = session.floorRequest else { throw PackageIssue("Missing next request.") }
        let pending = try await start(next)
        session.selectFloor(lower)
        precondition(session.floorRequest == next && session.displayedFloor == lower)
        precondition(scene.selectedFloor == roof && scene.graph.revision == original)
        scene.framing.turnModel(clockwise: 0.2)
        let camera = scene.framing.matrix
        let imports = session.importCount
        session.holdInteriorForTest = false
        await pending.value
        precondition(session.floorFailure == nil && scene.selectedFloor == lower && scene.framing.matrix == camera)
        checkSkin(inside: true)
        precondition(scene.contents["interior"]?.root.children.count == 1)
        precondition(scene.contents["exterior"]?.picking.keys == outside)
        let staticIDs = scene.contents.filter { stage in
            stage.value.handles.values.allSatisfy { $0.object?.seasons == nil }
        }.mapValues { Set($0.picking.keys) }
        session.selectFloor(roof)
        var winter = Sunlight()
        winter.mode = .winter
        scene.setSunlight(winter)
        session.selectFloor(lower)
        for (key, ids) in staticIDs {
            precondition(scene.contents[key].map { Set($0.picking.keys) == ids } == true)
        }
        for floor in [roof, upper, lower, roof] {
            session.selectFloor(floor)
            precondition(session.floorRequest == nil && session.importCount == imports)
            checkSkin(inside: floor != roof)
            precondition(scene.contents["exterior"]?.picking.keys == outside)
        }
        session.selectFloor(lower)
        session.changeMode(.perspective)
        precondition(scene.framing.mode == .perspective && scene.framing.matrix == camera)
        precondition(scene.selectedFloor == roof && session.displayedFloor == roof)
        checkSkin(inside: false)
        session.selectFloor(upper)
        session.changeMode(.elevation(.front))
        session.changeMode(.perspective)
        precondition(scene.selectedFloor == upper)

        let loading = ModelSession(url)
        try await loading.prepare()
        loading.selectFloor(upper)
        precondition(loading.floorRequest != nil && loading.displayedFloor == upper)
        loading.changeMode(.perspective)
        precondition(loading.displayedFloor == roof && loading.floorRequest == nil)
        print("Early selection, retry, cancellation, camera, skin picking, reuse and Iso roof restoration passed.")
    }

    private static func checkResume(_ url: URL, output: URL) async throws {
        let saved: ViewerState
        let matrix: simd_float4x4
        do {
            let session = ModelSession(url)
            try await session.prepare()
            guard let scene = session.scene, let floor = scene.floors.last, floor.cutY != nil else {
                throw PackageIssue("Expected a building with removable floors.")
            }
            scene.framing.turnModel(clockwise: 0.8)
            scene.framing.drag(.init(width: 45, height: -35), in: size)
            scene.framing.magnify(1.8)
            var light = Sunlight(mode: .summer)
            light.fraction = 0.65
            scene.setSunlight(light)
            session.controlsHidden = true
            session.selectFloor(floor)
            matrix = scene.framing.viewMatrix(in: size)
            guard let view = session.viewerState, view.floor == floor.id, view.lighting == "summer" else {
                throw PackageIssue("Failed to capture pending view.")
            }
            saved = view
        }
        let data = try JSONEncoder().encode(saved)
        let reopened = ModelSession(url, restoring: try JSONDecoder().decode(ViewerState.self, from: data))
        try await reopened.prepare()
        if let id = reopened.floorRequest { await reopened.fulfillFloorRequest(id) }
        guard let scene = reopened.scene, let view = reopened.viewerState,
              scene.selectedFloor?.id == saved.floor, reopened.floorFailure == nil,
              view.lighting == saved.lighting, view.time == saved.time, view.controlsHidden,
              view.camera.zoom == saved.camera.zoom, view.camera.mode == saved.camera.mode,
              simd_almost_equal_elements(matrix, scene.framing.viewMatrix(in: size), 0.0001),
              try await !reopened.changedOnDisk() else { throw PackageIssue("Resume mismatch.") }
        try render(scene, to: output)
        print("Restored camera, pending floor, sunlight, controls and unchanged revision passed.")
    }

    // Exercise actual view-owned loading, not the offscreen renderer.
    private static func checkLoading(_ url: URL, expectsPreview: Bool) async throws {
        let session = ModelSession(url)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 480),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: ContentView(reviewing: session).environment(\.scenePhase, .active))
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        var sawPreview = false, last = 0.0, changes = 0
        let deadline = ContinuousClock.now + .seconds(90)
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(16))
            if let error = session.failure { throw PackageIssue(error) }
            if let image = session.preview {
                guard max(image.width, image.height) <= 1600 else { throw PackageIssue("Oversized preview.") }
                sawPreview = true
            }
            if let fraction = session.openingProgress?.fraction {
                guard (last...1).contains(fraction) else { throw PackageIssue("Invalid loading progress.") }
                if fraction > last { changes += 1 }
                last = fraction
            }
            if session.totalTime != nil, let scene = session.scene, scene.demand.frames > 0,
               session.preview == nil, session.status == nil, session.openingProgress == nil {
                guard expectsPreview == sawPreview, !expectsPreview || changes > 0 else {
                    throw PackageIssue("Missing progress or unexpected preview.")
                }
                print("Opening preview:", sawPreview, "progress updates:", changes, "live frames:", scene.demand.frames)
                return
            }
        }
        throw PackageIssue("No live model after opening.")
    }

    static func runIfRequested() {
        let args = CommandLine.arguments
        guard args.count == 4, ["--check-loading", "--check-choices", "--render-cutaways", "--render-background", "--render-lighting", "--check-floors", "--check-shadows", "--check-interior", "--check-window", "--check-resume", "--check-reopen", "--check-room", "--render-site", "--render-views", "--profile-model", "--render-model", "--render-orbit", "--render-stages"].contains(args[1]) else { return }
        Task { @MainActor in
            do {
                if args[1] == "--check-loading" {
                    try await checkLoading(URL(fileURLWithPath: args[2]), expectsPreview: args[3] == "preview")
                    exit(0)
                }
                if args[1] == "--check-floors" {
                    try await checkFloors(URL(fileURLWithPath: args[2]))
                    exit(0)
                }
                if args[1] == "--check-resume" {
                    try await checkResume(URL(fileURLWithPath: args[2]), output: URL(fileURLWithPath: args[3]))
                    exit(0)
                }
                if args[1] == "--check-reopen" {
                    for path in Array(repeating: [args[2], args[3]], count: 4).flatMap({ $0 }) {
                        weak var previous: BuildingScene?
                        weak var texture: MTLTexture?
                        weak var vertex: MTLBuffer?
                        weak var content: StageContents?
                        weak var finish: PBRMaterial?
                        do {
                            let session = ModelSession(URL(fileURLWithPath: path))
                            try await session.prepare()
                            guard let scene = session.scene else { throw PackageIssue("Empty scene.") }
                            previous = scene
                            content = scene.contents["shared"]
                            vertex = content?.original.opaqueInstances.first?.primitive.mesh.vertexBuffer
                            finish = content?.original.opaqueInstances.first?.material
                            texture = content?.original.opaqueInstances.flatMap { $0.material.textureBindings.map(\.texture) }.max(by: { $0.width < $1.width })
                            try checkDemand(scene)
                            if ProcessInfo.processInfo.environment["MAQUETTE_LOAD_ONLY"] != "1" {
                                try autoreleasepool {
                                    let renderer = try OffscreenRenderer(size: size, colorUsage: Shadows.requiredColorUsage,
                                                                         depthUsage: Shadows.requiredDepthUsage)
                                    let lighting = scene.lightingFrame
                                    let element = SceneGraphElement(sceneGraph: scene.graph, camera: scene.camera,
                                        cameraMatrix: scene.framing.viewMatrix(in: size), aspectRatio: Float(size.width / size.height),
                                        renderers: lighting.renderers, cameraOverride: scene.projection(for: scene.framing, in: size),
                                        shadows: lighting.shadows, sampleCount: samples(scene))
                                    _ = try renderer.render(element)
                                }
                            }
                        }
                        try await Task.sleep(for: .milliseconds(350))
                        guard previous == nil else { throw PackageIssue("Retained a closed scene.") }
                        print("alive stage/vertex/material/texture", content != nil, vertex != nil, finish != nil, texture != nil)
                        print("closed", FrameMeter.footprint() ?? 0, "Metal", MTLCreateSystemDefaultDevice()?.currentAllocatedSize ?? 0, "peak", FrameMeter.footprint(peak: true) ?? 0)
                    }
                    exit(0)
                }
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
                if ["--render-model", "--render-site", "--render-lighting", "--check-shadows"].contains(args[1]) {
                    scene.framing.mode = .reference
                }
                if args[1] == "--check-choices" {
                    try checkChoices(scene, output: output)
                    exit(0)
                }
                if args[1] == "--render-cutaways" {
                    try await cutaways(scene, session: session, to: output)
                    exit(0)
                }
                if args[1] == "--render-background" {
                    try renderBackground(scene, to: output)
                    exit(0)
                }
                if args[1] == "--render-lighting" {
                    try renderLighting(scene, to: output)
                    exit(0)
                }
                if args[1] == "--check-interior" {
                    guard let floor = scene.floors.last, floor.cutY != nil, scene.contents["interior"] == nil else {
                        throw PackageIssue("Expected a deferred room with floors.")
                    }
                    scene.selectFloor(floor)
                    let camera = scene.framing.matrix
                    let revision = scene.revision
                    session.holdInteriorForTest = true
                    defer { session.holdInteriorForTest = false }
                    let first = Task { try await session.loadInterior() }
                    let second = Task { try await session.loadInterior() }
                    for _ in 0..<500 where session.waiterCount != 2 {
                        try await Task.sleep(for: .milliseconds(2))
                    }
                    guard session.waiterCount == 2 else { throw PackageIssue("Waiters did not overlap.") }
                    let cancelFirst = args[3] == "first"
                    let cancelled = cancelFirst ? first : second
                    cancelled.cancel()
                    do {
                        try await cancelled.value
                        throw PackageIssue("Cancelled waiter unexpectedly finished.")
                    } catch is CancellationError {}
                    guard session.waiterCount == 1 else { throw PackageIssue("Lost the remaining waiter.") }
                    session.holdInteriorForTest = false
                    try await (cancelFirst ? second : first).value
                    try await session.loadInterior()
                    guard session.importCount == 1, scene.contents["interior"] != nil, scene.revision == revision + 1,
                          scene.selectedFloor == floor, scene.framing.matrix == camera else {
                        throw PackageIssue("Late interior changed the view or loaded twice.")
                    }
                    print("Deferred interior passed.")
                    exit(0)
                }
                if args[1] == "--check-window" {
                    try await checkWindow(scene, session: session)
                    exit(0)
                }
                if args[1] == "--check-room" {
                    try checkRoom(scene)
                    exit(0)
                }
                if args[1] == "--check-shadows" {
                    try await checkShadows(scene, to: output)
                    exit(0)
                }
                if args[1] == "--render-views" {
                    try await views(scene, session: session, to: output)
                    exit(0)
                }
                if args[1] == "--profile-model" {
                    try await profile(scene, mode: args[3], opened: start)
                    exit(0)
                }
                if ProcessInfo.processInfo.environment["MAQUETTE_CLOSE"] == "1" {
                    scene.framing.magnify(6)
                }
                if args[1] == "--render-site" { scene.framing.magnify(0.36) }
                if args[1] == "--render-orbit" { move(&scene.framing) }
                if ProcessInfo.processInfo.environment["MAQUETTE_MOVING"] == "1" { scene.cameraMoved() }
                try render(scene, to: output)
                exit(0)
            } catch { print(error); exit(1) }
        }
    }

    // Exercise the handoff on the real graph. One opaque slot can contain
    // many primitives; all must leave the resident draw together, even in motion.
    private static func checkScenery(_ scene: BuildingScene, floor: Building.Floor) throws {
        let stages = scene.contents.values.filter { $0.info.isoBlockers != nil && $0.info.includes(floor) }
        guard !stages.isEmpty else { return }
        let lowered = scene.activeCut.loweredGroups
        defer { for stage in stages { stage.applyCut(scene.cutMask == nil ? lowered : []) } }
        for stage in stages { stage.applyCut([]) }
        let full = scene.graph.presentation().meshes
        for stage in stages {
            let candidates = stage.blockers(on: floor.id)
            let entries = full.filter { $0.renderingOrder == stage.order && $0.material is ResidentSurface }
            print("Iso candidates", stage.label, candidates.count, "resident opaque entries", entries.count)
            guard let group = candidates.keys.sorted().first(where: { key in
                guard let index = Int(key.split(separator: ":").last ?? ""),
                      let members = stage.info.isoBlockers?[index] else { return false }
                return entries.contains { entry in
                    guard let node = stage.picking[entry.nodeID]?.node else { return false }
                    return members.contains(node)
                }
            }), let index = Int(group.split(separator: ":").last ?? ""),
                  let members = stage.info.isoBlockers?[index] else { continue }
            let ids = Set(stage.picking.compactMap { members.contains($0.value.node) ? $0.key : nil })
            let solids = entries.filter { ids.contains($0.nodeID) }
            guard let sample = solids.first?.material as? ResidentSurface, sample.slot != 0 else {
                throw PackageIssue("Missing resident scenery slot.")
            }
            for shown in [false, true, false, true] {
                stage.setVisible(shown, group: group)
                let meshes = scene.graph.presentation().meshes
                let batch = meshes.filter { $0.renderingOrder == stage.order && $0.material is ResidentSurface }
                let motion = batch.filter { $0.categoryBitMask & ResidentStage.motionMask != 0 }
                let visible = meshes.filter { ids.contains($0.nodeID) }
                let slots = sample.stage.activeSlots(batch)
                guard slots == sample.stage.activeSlots(motion), slots[sample.slot] == shown,
                      batch.count == entries.count - (shown ? 0 : solids.count),
                      visible.count == (shown ? ids.count : 0),
                      visible.allSatisfy({ $0.opacity == 1 && $0.castsShadow &&
                          scene.placement(for: $0.nodeID) != nil })
                else { throw PackageIssue("Incorrect scenery handoff for \(stage.label) (visible: \(shown)).") }
            }
            print("Checked immediate hide and restore for", stage.label, ids.count, "parts")
        }
    }

    private static func cutaways(_ scene: BuildingScene, session: ModelSession, to output: URL) async throws {
        let env = ProcessInfo.processInfo.environment
        guard let level = scene.cutaway?.levels.first(where: { $0.floor == env["MAQUETTE_FLOOR"] }),
              let floor = scene.floors.first(where: { $0.id == level.floor }),
              let room = level.rooms.first(where: { $0.id == env["MAQUETTE_ROOM"] })
        else { throw PackageIssue("Specify a cutaway floor and room ID.") }
        scene.cutawayViewport = size
        session.selectFloor(floor)
        if let id = session.floorRequest { await session.fulfillFloorRequest(id) }
        guard scene.selectedFloor == floor else { throw PackageIssue("Floor load failed.") }
        func checkVisibility() throws {
            let lowered = scene.activeCut.loweredGroups
            guard scene.contents.values.allSatisfy({ $0.matchesCut(lowered, mask: scene.cutMask) }) else {
                throw PackageIssue("Cutaway visibility did not change immediately.")
            }
        }
        try checkVisibility()
        if let other = scene.floors.first(where: { $0 != floor && $0.cutY != nil }) {
            for target in [other, floor, other, floor] {
                session.selectFloor(target)
                guard scene.selectedFloor == target else { throw PackageIssue("Floor switch failed.") }
                try checkVisibility()
            }
            print("Immediate floor switches passed:", floor.id, other.id)
        }
        try checkScenery(scene, floor: floor)
        let center = room.outline.reduce(SIMD2<Float>.zero, +) / Float(room.outline.count)
        let point = SIMD3(center.x, (room.baseY ?? level.baseY) + level.lowHeight, center.y)
        let initial = scene.framing
        func pose(_ angle: Float) -> OrbitCamera {
            var camera = initial
            camera.turnModel(clockwise: angle)
            camera.magnify(Float(env["MAQUETTE_ZOOM"] ?? "") ?? 8)
            let delta = point - camera.target
            let scale = Float(size.height) / (2 * camera.halfHeight(in: size))
            let x = dot(SIMD4(delta, 0), camera.matrix.columns.0)
            let y = dot(SIMD4(delta, 0), camera.matrix.columns.1)
            camera.drag(CGSize(width: CGFloat(-x * scale), height: CGFloat(y * scale)), in: size)
            return camera
        }
        if env["MAQUETTE_MOVIE"] == "1" {
            let renderer = try OffscreenRenderer(size: size, colorUsage: Shadows.requiredColorUsage,
                                                 depthUsage: Shadows.requiredDepthUsage)
            let base = output.deletingPathExtension()
            scene.framing = pose(0)
            try checkVisibility()
            let dt: Float = 1.0 / 30
            var previous = scene.activeCut.loweredGroups
            var changes = 0
            let initialRoots = scene.contents.mapValues { $0.root.children.map(\.id) }
            scene.cameraMoved()
            let revision = scene.graph.revision
            // Cross a diagonal, reverse, then turn through a full revolution.
            for frame in 0..<210 {
                let degrees: Float
                switch frame {
                case 0..<25: degrees = Float(frame) * 2
                case 25..<40: degrees = 50 - Float(frame - 25) * 2
                default: degrees = min(360, 20 + Float(frame - 40) * 2.25)
                }
                scene.cameraMoved()
                scene.framing = pose(degrees * .pi / 180)
                scene.demand.sceneView(updateAtTime: Float(frame) * dt, deltaTime: dt)
                try checkVisibility()
                let groups = scene.activeCut.loweredGroups
                if groups != previous { changes += 1 }
                previous = groups
                guard scene.cutMask != nil, scene.graph.revision == revision else {
                    throw PackageIssue("Cutaway rebuilt the scene during motion.")
                }
                guard scene.contents.mapValues({ $0.root.children.map(\.id) }) == initialRoots else {
                    throw PackageIssue("Stage changed during rotation.")
                }
                let path = base.appendingPathExtension(String(String(1000 + frame).suffix(3)) + ".png")
                try autoreleasepool { try render(scene, to: path, using: renderer) }
                if frame.isMultiple(of: 30) { print("Frame", frame, "visibility changes", changes) }
            }
            guard changes > 0 else { throw PackageIssue("No visibility changes during rotation.") }
            try await Task.sleep(for: .milliseconds(320))
            guard !scene.moving, scene.graph.revision == revision else {
                throw PackageIssue("Overcast repacked the scene after motion.")
            }
            try checkVisibility()
            scene.setSunlight(Sunlight(mode: .summer))
            guard scene.cutMask == nil, scene.lightingFrame.shadows != nil else {
                throw PackageIssue("Missing direct light or shadow casters.")
            }
            try checkVisibility()
            scene.cameraMoved()
            scene.framing = pose(.pi / 2)
            guard scene.cutMask != nil, scene.lightingFrame.shadows == nil else {
                throw PackageIssue("Direct light did not enter preview.")
            }
            try checkVisibility()
            try await Task.sleep(for: .milliseconds(320))
            guard !scene.moving, scene.cutMask == nil, scene.lightingFrame.shadows != nil else {
                throw PackageIssue("Motion mask did not clear before shadows.")
            }
            try checkVisibility()
            print("Stable graph through", changes, "cut changes; restored full-quality visibility.")
            return
        }
        for index in 0..<4 {
            let camera = pose(Float(index) * .pi / 2)
            scene.reviewOrdinaryFloor = true
            scene.framing = camera
            scene.reviewOrdinaryFloor = false
            try checkVisibility()
            guard scene.activeCut.rooms.contains(room.id) else { throw PackageIssue("Room not centered.") }
            let cut = scene.activeCut
            print("Iso scenery hidden:", cut.scenery.sorted())
            print(index, cut.rooms.count, "rooms", cut.walls.sorted(), cut.lower.count, cut.hidden.count)
            let base = output.deletingPathExtension()
            try render(scene, to: base.appendingPathExtension("\(index).png"))
            scene.reviewOrdinaryFloor = true
            if index == 0, !cut.loweredGroups.isEmpty {
                try checkVisibility()
                scene.cameraMoved()
                guard scene.graph.environment.ambientOcclusion == nil,
                      scene.projection(for: camera, in: size).categoryBitMask == ResidentStage.motionMask
                else { throw PackageIssue("Motion shading did not start.") }
                try await Task.sleep(for: .milliseconds(320))
                guard !scene.moving, scene.graph.environment.ambientOcclusion != nil,
                      scene.projection(for: camera, in: size).categoryBitMask == .max
                else { throw PackageIssue("Lighting did not return after camera motion.") }
            }
            try checkVisibility()
            guard scene.activeCut == .init() else { throw PackageIssue("Failed to restore walls.") }
            try render(scene, to: base.appendingPathExtension("\(index).ordinary.png"))
            scene.reviewOrdinaryFloor = false
            try checkVisibility()
            guard scene.activeCut == cut else { throw PackageIssue("Failed to restore cut.") }
        }
    }

    private static func checkShadows(_ scene: BuildingScene, to output: URL) async throws {
        #if MAQUETTE_PROFILE
        let enabled = ProcessInfo.processInfo.environment["MAQUETTE_NO_CACHE"] != "1"
        #else
        let enabled = true
        #endif
        func capture(_ name: String, hit: Bool) async throws {
            if hit && enabled {
                for _ in 0..<100 where !scene.lightingFrame.reused {
                    try await Task.sleep(for: .milliseconds(5))
                }
            }
            let reused = scene.lightingFrame.reused
            guard reused == (hit && enabled) else {
                throw PackageIssue("Unexpected shadow reuse for \(name): \(reused).")
            }
            let url = output.appendingPathExtension(name + ".png")
            try autoreleasepool { try render(scene, to: url) }
            print(name, reused ? "cached" : "fresh")
        }
        scene.setSunlight(Sunlight(mode: .summer))
        try await capture("opening", hit: false)
        try await capture("same", hit: true)
        move(&scene.framing)
        try await capture("orbit", hit: true)
        scene.framing.magnify(2)
        try await capture("zoom", hit: true)
        scene.setSun(direction: [4, 3, -1])
        try await capture("sun", hit: false)
        try await capture("relit", hit: true)
        if scene.contents.values.contains(where: { stage in
            stage.handles.values.contains { $0.selection == .object("chair-a") }
        }) {
            var edit = StageContents.Edit()
            edit.offsets = [.object("chair-a"): [0, 0, 3]]
            try scene.apply(edit)
            try await capture("edited", hit: false)
            try await capture("moved", hit: true)
        }
        if let floor = scene.floors.last, floor != scene.selectedFloor {
            scene.selectFloor(floor)
            try await capture("floor", hit: false)
            try await capture("cut", hit: true)
        }
    }

    private static func views(_ scene: BuildingScene, session: ModelSession, to output: URL) async throws {
        let initialCount = scene.graph.statistics.triangleCount
        func checkSite() throws {
            let cut = scene.selectedFloor?.cutY != nil
            let visible = scene.framing.mode == .iso || (!scene.framing.mode.flat && !cut)
            let drawn = Set(scene.graph.presentation().meshes.map(\.nodeID))
            for name in ["ground", "rim", "surround", "plants", "neighborhood"] {
                guard let stage = scene.contents[name] else { continue }
                let fallback = name == "rim" && stage.info.visibleOn == nil
                    && scene.contents["surround"]?.info.includes(scene.selectedFloor) == true
                let expected = visible && !fallback && stage.info.includes(scene.selectedFloor)
                let active = Set(stage.picking.values.map(\.node))
                for handle in stage.handles.values {
                    guard let floor = scene.selectedFloor, let ids = handle.object?.visibleOn else { continue }
                    let inSeason = handle.object?.seasons?.contains(scene.sunlight.mode.season) ?? true
                    guard active.contains(handle.node) == (ids.contains(floor.id) && inSeason) else {
                        throw PackageIssue("Incorrect floor membership in \(name).")
                    }
                }
                guard stage.picking.keys.allSatisfy({ drawn.contains($0) == expected }) else {
                    throw PackageIssue("Incorrect site visibility for \(name) in \(scene.framing.mode).")
                }
            }
        }
        func capture(_ suffix: String) throws {
            try checkSite()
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
        for (i, floor) in scene.floors.enumerated() {
            session.selectFloor(floor)
            if let id = session.floorRequest { await session.fulfillFloorRequest(id) }
            if let error = session.floorFailure { throw PackageIssue(error) }
            guard scene.selectedFloor == floor else { throw PackageIssue("Floor not selected.") }
            scene.framing.mode = .iso
            if i > 0 {
                try capture("iso-\(i)")
                scene.framing.mode = .perspective
                try checkSite()
                if i == 1 {
                    let saved = scene.framing
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let start = CGPoint(x: center.x + size.height * 0.08, y: center.y + size.height * 0.1)
                    scene.framing.reframe(from: start, to: center, factor: 2, in: size)
                    let focus = scene.framing.target
                    print("Perspective pivot", saved.target, "after pan", focus)
                    try capture("focus")
                    scene.framing.drag(CGSize(width: -max(size.width, size.height) / 2, height: 0), in: size)
                    let projected = scene.framing.viewMatrix(in: size).inverse * SIMD4(focus, 1)
                    guard abs(projected.x) + abs(projected.y) < 0.001, projected.z < 0 else {
                        throw PackageIssue("Perspective lost the centered subject during orbit.")
                    }
                    try capture("turn")
                    scene.framing = saved
                }
                scene.framing.mode = .iso
                try checkSite()
                if i == 1, scene.contents["rim"] != nil {
                    let saved = scene.framing
                    scene.framing.magnify(0.18)
                    try capture("iso-site")
                    scene.framing = saved
                    for label in ["plants", "neighborhood"] {
                        if let stage = scene.contents[label] {
                            print("Local", label, Set(stage.picking.values.map(\.node)).count, "of", stage.handles.count)
                        }
                    }
                }
            }
            scene.framing.mode = .elevation(.overhead)
            try capture("floor-\(i)")
        }
        if let first = scene.floors.first {
            session.selectFloor(first)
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
        let sampleCount = samples(scene)
        print("mode", mode, "samples", sampleCount, "size", size)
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
        let requireCache = ProcessInfo.processInfo.environment["MAQUETTE_REQUIRE_CACHE"] == "1"
        if requireCache { scene.setSunlight(Sunlight(mode: .summer)) }
        let direct = scene.sunlight.sample(scene.solar).intensity > 0
        for (phase, zoom) in paths {
            var reused = 0
            var camera = scene.initialCamera
            camera.mode = .reference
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
                let lighting = scene.lightingFrame
                if lighting.reused { reused += 1 }
                guard (scene.graph.environment.ambientOcclusion == nil) == moving,
                      (scene.graph.environment.contactShadows == nil) == (moving || !direct),
                      (lighting.shadows == nil) == (moving || !direct) else {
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
                        renderers: lighting.renderers, cameraOverride: scene.projection(for: camera, in: size),
                        shadows: lighting.shadows, sampleCount: sampleCount)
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
            print(phase, "cached shadows", reused, "of", steps)
            if requireCache && (moving ? reused != 0 : reused < steps - 4) {
                throw PackageIssue("Unexpected shadow cache behavior during \(phase).")
            }
            print(phase, "median ms/p95", summary(wall), "gpu", summary(gpu),
                  "build", summary(build), "update", summary(update), "setup", summary(setup), "encode", summary(encode),
                  "MiB", (FrameMeter.footprint() ?? 0) >> 20, "Metal MiB", renderer.device.currentAllocatedSize >> 20)
        }
        #if MAQUETTE_PROFILE
        print("Completed shadow replays:", scene.completedReplays)
        if requireCache && scene.completedReplays == 0 { throw PackageIssue("No cached depth reached the GPU.") }
        let stages = resident.compactMap { ($0.material as? ResidentSurface)?.stage }
        let orders = Set(stages.filter { $0.renderedMatte }.map(\.order))
        print("Stages with matte draws:", orders.count)
        let prepared = Set(stages.filter { $0.completedPBR > 0 }.map(\.order))
        print("Stages with completed static PBR draws:", prepared.sorted())
        if ProcessInfo.processInfo.environment["MAQUETTE_REQUIRE_PBR"] == "1", prepared.isEmpty {
            throw PackageIssue("No prepared PBR draw reached the GPU.")
        }
        if ProcessInfo.processInfo.environment["MAQUETTE_REQUIRE_MATTE"] == "1", orders.isEmpty {
            throw PackageIssue("Expected motion shading, but no stage used it.")
        }
        #endif
    }

    private static func move(_ camera: inout OrbitCamera) {
        camera.mode = .reference
        // Preserve the reference orbit independently of interactive drag mappings.
        camera.orbit(yawBy: .pi * Float(1.0 / 3), tiltBy: .pi / 2 * Float(0.1))
        camera.reframe(from: CGPoint(x: size.width / 2, y: size.height / 2),
                       to: CGPoint(x: size.width * 15 / 32, y: size.height * 77 / 144),
                       factor: 1.45, in: size)
    }

    private static func renderBackground(_ scene: BuildingScene, to output: URL) throws {
        func capture(_ name: String, look: simd_quatf = .init(real: 1, imag: .zero)) throws {
            let path = output.deletingPathExtension().appendingPathExtension(name + ".png")
            try autoreleasepool { try render(scene, to: path, look: look) }
        }
        scene.setBackdrop(dark: false)
        try capture("light")
        scene.setBackdrop(dark: true)
        try capture("dark")
        for face in Elevation.allCases {
            scene.framing.mode = .elevation(face)
            try capture(face.rawValue.lowercased())
        }
        scene.framing.mode = .perspective
        try capture("perspective")
        scene.framing.mode = .gyro
        try capture("gyro", look: simd_quatf(angle: .pi / 2, axis: [0, 1, 0]))
    }

    private static func renderLighting(_ scene: BuildingScene, to output: URL) throws {
        let camera = scene.framing.matrix
        let floor = scene.selectedFloor
        let count = scene.graph.statistics.triangleCount
        func capture(_ mode: Sunlight.Mode, _ time: Double, _ name: String) throws {
            var light = Sunlight()
            light.mode = mode
            light.fraction = time
            scene.setSunlight(light)
            guard scene.lightingError == nil, scene.sunlight == light,
                  scene.framing.matrix == camera, scene.selectedFloor == floor else {
                throw PackageIssue("Lighting changed framing, floor or failed to apply.")
            }
            for stage in scene.contents.values {
                let drawn = Set(stage.picking.values.map(\.node))
                for handle in stage.handles.values {
                    guard let seasons = handle.object?.seasons else { continue }
                    guard drawn.contains(handle.node) == seasons.contains(mode.season) else {
                        throw PackageIssue("Incorrect seasonal visibility.")
                    }
                }
            }
            let sample = light.sample(scene.solar)
            guard (scene.lightingFrame.shadows != nil) == (sample.intensity > 0),
                  (scene.graph.environment.contactShadows != nil) == (sample.intensity > 0),
                  scene.graph.environment.ambientOcclusion != nil else {
                throw PackageIssue("Unexpected shadow pass for \(name)")
            }
            print(name, light.minute, sample.direction, sample.intensity, scene.graph.statistics.triangleCount)
            try render(scene, to: output.deletingPathExtension().appendingPathExtension(name + ".png"))
        }
        try capture(.overcast, 0.5, "overcast")
        try capture(.summer, 0.5, "summer")
        scene.editTime(true)
        var draft = scene.sunlight
        draft.fraction = 0.65
        scene.setSunlight(draft)
        try capture(.winter, 0.5, "winter")
        let switched = scene.revision
        scene.demand.sceneView(updateAtTime: 1, deltaTime: 0)
        precondition(scene.revision == switched)
        scene.editTime(true)
        draft = scene.sunlight
        draft.fraction = 0.5 + 5.0 / 18
        scene.setSunlight(draft)
        scene.editTime(false)
        try capture(.winter, 0.5 + 5.0 / 18, "winter-17")
        try capture(.winter, 1, "night")
        try capture(.summer, 0.5 + 5.0 / 18, "summer-17")
        try capture(.overcast, 0.5, "restored")
        guard count == scene.graph.statistics.triangleCount else { throw PackageIssue("Geometry did not restore.") }
    }

    private static func render(_ scene: BuildingScene, to output: URL,
                               look: simd_quatf = .init(real: 1, imag: .zero),
                               using existing: OffscreenRenderer? = nil) throws {
        let renderer = try existing ?? OffscreenRenderer(size: size, colorUsage: Shadows.requiredColorUsage,
                                             depthUsage: Shadows.requiredDepthUsage)
        let lighting = scene.lightingFrame
        let element = SceneGraphElement(sceneGraph: scene.graph, camera: scene.camera,
            cameraMatrix: scene.framing.viewMatrix(in: size, look: look), aspectRatio: Float(size.width / size.height),
            renderers: lighting.renderers, cameraOverride: scene.projection(for: scene.framing, in: size),
            shadows: lighting.shadows, sampleCount: samples(scene))
        let image = try renderer.render(element).cgImage
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw PackageIssue("Could not encode the review image.")
        }
        try data.write(to: output, options: .withoutOverwriting)
    }
}
#endif
