import CoreGraphics
import Foundation
import simd

@main
struct CameraChecks {
    // Independent projection: where does a fixed world point land in the viewport?
    static func project(_ world: SIMD3<Float>, _ camera: OrbitCamera, _ size: CGSize) -> SIMD2<Float> {
        let p = camera.matrix.inverse * SIMD4(world, 1)
        let scale = Float(size.height) / (2 * camera.halfHeight(in: size))
        return [Float(size.width / 2) + p.x * scale, Float(size.height / 2) - p.y * scale]
    }

    static func main() {
        var opening = matrix_identity_float4x4
        opening.columns.3 = [12, 4, 30, 1]
        let center = SIMD3<Float>(12, 4, -10)
        let initial = OrbitCamera(opening: opening, width: 40, height: 20, buildingCenter: center)
        let wide = CGSize(width: 800, height: 400)
        let tall = CGSize(width: 400, height: 800)
        precondition(initial.isAtOpening && initial.matrix == opening)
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
        camera.drag(CGSize(width: 200, height: 100), in: wide)
        precondition(camera.matrix.columns.2.x < 0 && camera.matrix.columns.2.y > 0)
        precondition(simd_distance(project(center, camera, wide), [400, 200]) < 0.001)
        for size in [wide, tall] {
            var view = camera
            let point = center + SIMD3<Float>(3, 1, 2)
            for factor: CGFloat in [2, 1, 100, 0.001, 1.5] {
                let from = project(point, view, size)
                let to = from + SIMD2<Float>(-31, 16)
                view.reframe(from: CGPoint(x: CGFloat(from.x), y: CGFloat(from.y)),
                             to: CGPoint(x: CGFloat(to.x), y: CGFloat(to.y)), factor: factor, in: size)
                precondition(simd_distance(project(point, view, size), to) < 0.002)
                if factor == 100 { precondition(view.zoom == 8) }
                if factor == 0.001 { precondition(view.zoom == 0.5) }
            }
            let before = view.matrix
            view.drag(.init(width: 2 * size.width, height: 0), in: size)
            precondition(simd_almost_equal_elements(view.matrix, before, 0.0001))
            view.orbit(yawBy: 0, tiltBy: .pi)
            precondition(abs(view.matrix.columns.2.y - 1) < 0.00001)
            precondition(abs(simd_determinant(view.matrix) - 1) < 0.00001)
        }
        // Replacing terrain depth with a more precise house depth must not
        // change the camera pose, even after the user has already moved.
        camera.reframe(from: .init(x: 50, y: 56), to: .init(x: 100, y: 20), factor: 2.5, in: wide)
        let live = camera.matrix
        for delta: Float in [20, -60, 0] {
            camera.refinePivot(center: center + [0, 0, delta])
            precondition(simd_almost_equal_elements(camera.matrix, live, 0.0001) && camera.zoom == 2.5)
        }
        var reset = initial
        reset.refinePivot(center: center + [0, 0, 22])
        precondition(reset.matrix == opening && reset.isAtOpening)
        camera = initial
        camera.drag(.init(width: 1, height: 1), in: .zero)
        precondition(camera.matrix == opening && camera.isAtOpening)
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
        print("Camera checks passed: elevations, perspective, motion, framing, pivot, drag, pinch + pan, limits and full turn")
    }
}
