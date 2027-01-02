import CoreGraphics
import Foundation
import simd

@main
struct CameraChecks {
    // Independent projection: where does a fixed world point land in the viewport?
    static func project(_ world: SIMD3<Float>, _ camera: OrbitCamera, _ size: CGSize) -> SIMD2<Float> {
        let p = camera.viewMatrix(in: size).inverse * SIMD4(world, 1)
        let halfHeight = camera.mode.hasDepth ? -p.z / sqrt(3) : camera.halfHeight(in: size)
        let scale = Float(size.height) / (2 * halfHeight)
        return [Float(size.width / 2) + p.x * scale, Float(size.height / 2) - p.y * scale]
    }

    static func checkDetailLimit() {
        let portrait = CGSize(width: 768, height: 1024)
        let landscape = CGSize(width: 1024, height: 768)
        for (width, height) in [(Float(64), Float(46)), (110, 62)] {
            let initial = OrbitCamera(opening: matrix_identity_float4x4, width: width, height: height,
                                      buildingCenter: [0, 0, -20])
            for mode in [CameraMode.iso, .elevation(.overhead), .elevation(.front)] {
                var camera = initial
                camera.mode = mode
                camera.magnify(1000, in: portrait)
                precondition(abs(camera.halfHeight(in: portrait) * 1.5 - 3) < 0.0001)
                var restored = initial
                restored.restore(camera.savedPose)
                precondition(restored.zoom == camera.zoom)
                precondition(abs(restored.halfHeight(in: landscape) * 2 - 3) < 0.0001)
                restored.magnify(0.5, in: landscape)
                precondition(abs(restored.halfHeight(in: landscape) * 2 - 6) < 0.0001)
                let point = restored.target + SIMD3<Float>(0.3, 0, 0.2)
                let p = project(point, restored, landscape)
                let anchor = CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
                restored.reframe(from: anchor, to: anchor, factor: 20, in: landscape)
                precondition(abs(restored.halfHeight(in: landscape) * 2 - 3) < 0.0001)
                precondition(simd_distance(project(point, restored, landscape), p) < 0.002)
                restored.mode = .perspective
                precondition(restored.zoom == 8)
            }
        }
        print("3 m Iso and 2D zoom limits, rotation, restore, pinch anchor and Perspective passed")
    }

    static func checkWalking(_ initial: OrbitCamera, in size: CGSize) {
        for mode in [CameraMode.iso, .elevation(.front), .gyro] {
            var camera = initial
            camera.mode = mode
            let pose = camera.savedPose
            camera.walk([0, 1], metres: 1)
            precondition(camera.savedPose == pose)
        }
        for look in [false, true] {
            var camera = initial
            camera.visit(eye: [0, 2, 8], target: [0, 2, 0], verticalFOV: 60, lookInPlace: look)
            let start = camera
            camera.orbit(yawBy: .pi / 2, tiltBy: 0.7)
            camera.magnify(2, in: size)
            let before = camera.viewMatrix(in: size)
            camera.walk([1, 1], metres: 2)
            let after = camera.viewMatrix(in: size)
            var vertical = camera
            vertical.walk(.zero, up: 1, metres: 2)
            let raised = vertical.viewMatrix(in: size)
            precondition(simd_distance(raised.columns.3 - after.columns.3, [0, 2, 0, 0]) < 0.0001)
            precondition(raised.columns.2 == after.columns.2)
            vertical.walk([1, 1], up: -1, metres: 2)
            let descent = vertical.viewMatrix(in: size).columns.3 - raised.columns.3
            precondition(simd_distance(descent, SIMD4<Float>(-1, -1, -1, 0) * (2 / sqrt(3))) < 0.0001)
            let diagonal = SIMD4<Float>(-1, 0, -1, 0) * sqrt(2)
            precondition(simd_distance(after.columns.3 - before.columns.3, diagonal) < 0.0001)
            precondition(after.columns.2 == before.columns.2 && camera.zoom == 2)
            var restored = start
            restored.restore(camera.savedPose)
            precondition(simd_almost_equal_elements(restored.viewMatrix(in: size), after, 0.0001))
            camera.walk([-1, -1], metres: 2)
            precondition(simd_almost_equal_elements(camera.viewMatrix(in: size), before, 0.0001))
        }
        print("Perspective walking, heading, level diagonals, look and restore passed")
    }

    static func checkLook(_ initial: OrbitCamera, in size: CGSize) {
        let eye = SIMD3<Float>(2, 1.6, 8), aim = SIMD3<Float>(2, 1.6, 0)
        var room = initial
        room.visit(eye: eye, target: aim, verticalFOV: 62, lookInPlace: true)
        let start = room
        let delta = CGSize(width: 80, height: 20)
        room.drag(delta, in: size)
        let view = room.viewMatrix(in: size)
        precondition(view.columns.3 == SIMD4(eye, 1))
        precondition(view.columns.2.x > 0 && view.columns.2.y < 0)
        room.twoFingers(from: .zero, CGPoint(x: 100, y: 0), to: CGPoint(x: 40, y: 8),
                        CGPoint(x: 240, y: 8), in: size)
        precondition(room.viewMatrix(in: size) == view && room.lensFOV < 62)
        var restored = start
        restored.restore(room.savedPose)
        precondition(restored.lensFOV == room.lensFOV)
        precondition(simd_almost_equal_elements(restored.viewMatrix(in: size), view, 0.0001))
        room.mode = .gyro
        let rotation = simd_quatf(angle: 1, axis: [0, 1, 0])
        precondition(room.viewMatrix(in: size, look: rotation).columns.3 == SIMD4(eye, 1))
        var outside = start
        outside.visit(eye: eye, target: aim, verticalFOV: 62)
        precondition(OrbitCamera.Flight(from: outside, to: start) == nil)
        precondition(OrbitCamera.Flight(from: start, to: outside) == nil)
        outside.drag(delta, in: size)
        precondition(simd_distance(outside.target, aim) < 0.0001)
        precondition(simd_distance(outside.viewMatrix(in: size).columns.3, SIMD4(eye, 1)) > 0.1)
        print("Look drag, pinch, lens, restore, gyro, flight exclusion and orbit passed")
    }

    static func checkFlight(_ initial: OrbitCamera, in size: CGSize) {
        var a = initial, b = initial
        a.visit(eye: [0, 0, 50], target: .zero, verticalFOV: 60)
        b.visit(eye: [0, 0, -50], target: .zero, verticalFOV: 40)
        guard let path = OrbitCamera.Flight(from: a, to: b) else { fatalError() }
        precondition(path.duration == 1.4)
        precondition(path.camera(at: 0).savedPose == a.savedPose)
        precondition(path.camera(at: 2).savedPose == b.savedPose)
        for i in 1...99 {
            let frame = path.camera(at: path.duration * Float(i) / 100)
            let eye = frame.viewMatrix(in: size).columns.3
            precondition(abs(simd_length(SIMD3(eye.x, eye.y, eye.z)) - 50) < 0.001)
            if i == 25 { precondition(eye.z > 40) }
            if i == 50 { precondition(abs(eye.z) < 0.001 && frame.verticalFOV == 50) }
            if i == 75 { precondition(eye.z < -40) }
        }

        // The short arc crosses the yaw seam. Start from an already zoomed view.
        a.visit(eye: [1, 0, -20], target: .zero, verticalFOV: 60)
        a.magnify(2)
        b.visit(eye: [2, 0, -5], target: [3, 0, 0], verticalFOV: 70)
        guard let crossing = OrbitCamera.Flight(from: a, to: b) else { fatalError() }
        let mid = crossing.camera(at: crossing.duration / 2)
        precondition(mid.viewMatrix(in: size).columns.3.z < -7)
        precondition(simd_distance(mid.target, [1.5, 0, 0]) < 0.0001)
        var restored = b
        restored.restore(mid.savedPose)
        precondition(simd_almost_equal_elements(restored.viewMatrix(in: size), mid.viewMatrix(in: size), 0.0001))
        precondition(restored.verticalFOV == 65)
        precondition(OrbitCamera.Flight(from: initial, to: b) == nil)
        a.mode = .gyro
        precondition(OrbitCamera.Flight(from: a, to: b) == nil)
        print("Camera flight: eased orbit, short arc, zoom, pivot, lens, resume and exact endpoints passed")
    }

    static func main() {
        var opening = matrix_identity_float4x4
        opening.columns.3 = [12, 4, 30, 1]
        let center = SIMD3<Float>(12, 4, -10)
        let initial = OrbitCamera(opening: opening, width: 40, height: 20, buildingCenter: center)
        let wide = CGSize(width: 800, height: 400)
        let tall = CGSize(width: 400, height: 800)
        checkDetailLimit()
        checkWalking(initial, in: wide)
        checkLook(initial, in: wide)
        checkLook(initial, in: tall)
        checkFlight(initial, in: wide)
        precondition(initial.isAtOpening)
        var station = initial
        let eye = SIMD3<Float>(1.5, 0.2, -1)
        let aim = SIMD3<Float>(3, 0, 0)
        station.visit(eye: eye, target: aim, verticalFOV: 74)
        for size in [wide, tall] {
            let transform = station.viewMatrix(in: size)
            precondition(simd_distance(transform.columns.3, SIMD4(eye, 1)) < 0.0001)
            precondition(simd_distance(transform.columns.2, SIMD4(simd_normalize(eye - aim), 0)) < 0.0001)
            precondition(abs(station.halfHeight(in: size) - simd_distance(eye, aim) * tan(37 * Float.pi / 180)) < 0.0001)
        }
        let iso = initial.matrix
        let back = iso.columns.2
        precondition(abs(back.y - 0.5) < 0.00001 && abs(abs(back.x) - abs(back.z)) < 0.00001)
        precondition(abs(iso.columns.0.y) < 0.00001)
        let diagonal = project(center + [1, 0, 0], initial, wide) - project(center, initial, wide)
        precondition(abs(abs(diagonal.x) - 2 * abs(diagonal.y)) < 0.001)
        for size in [wide, tall] {
            var model = initial
            let corner = center + SIMD3<Float>(2, 1, -3)
            let start = project(corner, model, size)
            model.drag(.init(width: 72, height: -31), in: size)
            precondition(simd_distance(project(corner, model, size), start + [72,-31]) < 0.001)
            precondition(model.matrix.columns.2 == back && model.zoom == 1)
            model.orbit(yawBy: 1, tiltBy: 1)
            precondition(model.matrix.columns.2 == back)
            // Move and double the span while twisting clockwise through 90°.
            // The midpoint stays on the same horizontal-plane point, not both
            // endpoints: the model changes aspect as different faces come into view.
            let scale = 2 * model.halfHeight(in: size) / Float(size.height)
            let x = (130 - Float(size.width / 2)) * scale
            let y = (Float(size.height / 2) - 140) * scale
            let ray = model.matrix * SIMD4(x, y, 0, 1)
            let at = ray - back * ((ray.y - center.y) / back.y)
            let anchor = SIMD3(at.x, at.y, at.z)
            model.twoFingers(from: .init(x: 80, y: 140), .init(x: 180, y: 140),
                             to: .init(x: 156, y: 80), .init(x: 156, y: 280), in: size)
            let turned = model.matrix
            precondition(model.zoom == 2 && abs(turned.columns.0.y) < 0.00001)
            precondition(simd_distance(turned.columns.2, [back.z, back.y, -back.x, 0]) < 0.00001)
            precondition(simd_distance(project(anchor, model, size), [156,180]) < 0.002)
            let top = project(anchor + [0, 2, 0], model, size)
            precondition(abs(top.x - 156) < 0.002 && top.y < 180)
            model.drag(.init(width: 15, height: 20), in: size)
            precondition(simd_distance(project(anchor, model, size), [171,200]) < 0.002)
            let panned = model.matrix
            model.refinePivot(center: center + [0, 3, 3])
            precondition(simd_almost_equal_elements(model.matrix, panned, 0.0001))
            model.mode = .perspective
            precondition(simd_almost_equal_elements(model.matrix, panned, 0.0001))
            let focus = model.target
            let middle = SIMD2<Float>(Float(size.width / 2), Float(size.height / 2))
            precondition(simd_distance(project(focus, model, size), middle) < 0.002)
            model.drag(.init(width: 30, height: 50), in: size)
            let direction = model.matrix.columns.2
            precondition(simd_distance(project(focus, model, size), middle) < 0.002)
            model.mode = .iso
            let leveled = model.matrix.columns.2
            precondition(abs(leveled.y - 0.5) < 0.00001)
            precondition(abs(atan2(leveled.x, leveled.z) - atan2(direction.x, direction.z)) < 0.00001)
            precondition(simd_distance(project(focus, model, size), middle) < 0.002)
            var spin = initial
            for _ in 0..<4 {
                spin.turnModel(clockwise: .pi / 2)
                precondition(simd_distance(project(center, spin, size),
                                           project(center, initial, size)) < 0.002)
            }
            precondition(simd_almost_equal_elements(spin.matrix, iso, 0.0001))
        }
        precondition(initial.halfHeight(in: wide) == 10 && initial.halfHeight(in: tall) == 40)
        var world = OrbitCamera(opening: opening, width: 40, height: 20, buildingCenter: center, hasSurround: true)
        world.magnify(0.001)
        precondition(world.zoom == 0.05 && world.halfHeight(in: wide) == 200)
        let pulledBack = world.viewMatrix(in: wide)
        precondition(pulledBack.columns.3.z > opening.columns.3.z)
        let pointInView = pulledBack.inverse * SIMD4(center, 1)
        precondition(abs(pointInView.x) + abs(pointInView.y) < 0.001)
        world.mode = .elevation(.front)
        precondition(world.viewMatrix(in: wide) == world.matrix)
        var camera = initial
        camera.mode = .perspective
        camera.drag(CGSize(width: 300, height: 100), in: wide)
        var portrait = initial
        portrait.mode = .perspective
        portrait.drag(CGSize(width: 300, height: 100), in: tall)
        precondition(portrait.matrix == camera.matrix)
        precondition(camera.matrix.columns.2.x < 0 && camera.matrix.columns.2.y > 0)
        precondition(simd_distance(project(center, camera, wide), [400, 200]) < 0.001)
        for size in [wide, tall] {
            var view = camera
            let point = center + SIMD3<Float>(1, 0, 0.5)
            for factor: CGFloat in [2, 1, 100, 0.001, 1.5] {
                let from = project(point, view, size)
                let to = from + SIMD2<Float>(-31, 16)
                view.reframe(from: CGPoint(x: CGFloat(from.x), y: CGFloat(from.y)),
                             to: CGPoint(x: CGFloat(to.x), y: CGFloat(to.y)), factor: factor, in: size)
                precondition(simd_distance(project(point, view, size), to) < 0.002)
                precondition(abs(view.target.y - center.y) < 0.0001)
                if factor == 100 { precondition(view.zoom == 8) }
                if factor == 0.001 { precondition(view.zoom == 0.5) }
            }
            let before = view.matrix
            view.drag(.init(width: 2 * max(size.width, size.height), height: 0), in: size)
            precondition(simd_almost_equal_elements(view.matrix, before, 0.0001))
            view.orbit(yawBy: 0, tiltBy: .pi)
            precondition(abs(view.matrix.columns.2.y - 1) < 0.00001)
            precondition(abs(simd_determinant(view.matrix) - 1) < 0.00001)
            view.orbit(yawBy: 0, tiltBy: -.pi)
            let focus = view.target
            view.reframe(from: .zero, to: .zero, factor: 2, in: size)
            precondition(simd_distance(view.target, focus) < view.halfHeight(in: size) * 8)
            precondition(abs(view.target.y - center.y) < 0.0001)
        }
        // Replacing terrain depth with a more precise house depth must not
        // change the camera pose, even after the user has already moved.
        camera.reframe(from: .init(x: 50, y: 56), to: .init(x: 100, y: 20), factor: 2.5, in: wide)
        let live = camera.matrix
        let liveEye = camera.viewMatrix(in: wide)
        for delta: Float in [20, -60, 0] {
            camera.refinePivot(center: center + [0, 0, delta])
            precondition(camera.viewMatrix(in: wide) == liveEye)
            precondition(simd_almost_equal_elements(camera.matrix, live, 0.0001) && camera.zoom == 2.5)
        }
        var reset = initial
        reset.refinePivot(center: center + [0, 0, 22])
        precondition(reset.matrix == iso && reset.isAtOpening)
        camera = initial
        camera.drag(.init(width: 1, height: 1), in: .zero)
        precondition(camera.matrix == iso && camera.isAtOpening)
        let prior = camera.matrix
        for face in Elevation.allCases {
            camera.mode = .elevation(face)
            let matrix = camera.matrix
            precondition(abs(simd_determinant(matrix) - 1) < 0.0001)
            precondition(simd_distance(project(center, camera, wide), [400, 200]) < 0.001)
            let before = camera
            camera.drag(.init(width: 20, height: 5), in: wide)
            precondition(camera.matrix.columns.2 == matrix.columns.2)
            precondition(simd_distance(project(center, camera, wide), [420, 205]) < 0.001)
            camera = before
        }
        camera.mode = .iso
        precondition(camera.matrix == prior)
        var angled = OrbitCamera(opening: opening, width: 40, height: 20, buildingCenter: center, frontYaw: 90)
        let oblique = OrbitCamera(opening: opening, width: 40, height: 20, buildingCenter: center, frontYaw: 27)
        let front = simd_quatf(angle: 27 * .pi / 180, axis: [0, 1, 0])
        let facing = oblique.matrix.columns.2
        let local = front.inverse.act(SIMD3(facing.x, facing.y, facing.z))
        precondition(local.x < 0 && local.z > 0 && abs(local.x + local.z) < 0.00001)
        precondition(abs(local.y - 0.5) < 0.00001)
        angled.mode = .elevation(.front)
        precondition(simd_distance(angled.matrix.columns.2, [1,0,0,0]) < 0.0001)
        for size in [wide, tall] {
            camera.mode = .perspective
            let pose = camera.viewMatrix(in: size)
            let eyeSpace = pose.inverse * SIMD4(center, 1)
            precondition(abs(-eyeSpace.z / sqrt(3) - camera.halfHeight(in: size)) < 0.001)
            camera.mode = .gyro
            precondition(camera.viewMatrix(in: size) == pose)
            let look = simd_quatf(angle: 0.35, axis: [0,1,0])
            let turned = camera.viewMatrix(in: size, look: look)
            precondition(turned.columns.3 == pose.columns.3 && turned.columns.2 != pose.columns.2)
        }
        print("Camera checks passed: 2:1 Iso, pan, upright turntable, handoff, elevations, perspective, motion, framing, pivot, drag, pinch + pan, limits and full turn")
    }
}
