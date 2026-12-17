import CoreGraphics
import Foundation
import simd

nonisolated enum Elevation: String, CaseIterable {
    case overhead = "Overhead", front = "Front", right = "Right", back = "Back", left = "Left"

    var axes: simd_float3x3 {
        let x = SIMD3<Float>(1, 0, 0), y = SIMD3<Float>(0, 1, 0), z = SIMD3<Float>(0, 0, 1)
        switch self {
        case .overhead: return .init(x, -z, y)
        case .front: return .init(x, y, z)
        case .right: return .init(-z, y, x)
        case .back: return .init(-x, y, -z)
        case .left: return .init(z, y, -x)
        }
    }
}

nonisolated enum CameraMode: Hashable {
    case iso, elevation(Elevation), perspective, gyro
    #if os(macOS)
    // Unlisted orthographic camera for matched export and profiling runs.
    case reference
    #endif
    var flat: Bool { if case .elevation = self { true } else { false } }
    var hasDepth: Bool { self == .perspective || self == .gyro }
}

/// Points are measured from the top left. Camera-local up is positive Y.
nonisolated struct OrbitCamera {
    var mode: CameraMode = .iso
    private let frontRotation: simd_float3x3
    private let opening: simd_float4x4
    private let width: Float
    private let height: Float
    private var distance: Float
    private let elevation: Float
    private let pitchAxis: SIMD3<Float>
    private let isoOpening: simd_float4x4
    private var isoHeading: Float = 0
    private var isoDepth: Float
    private var yaw: Float = 0
    private var tilt: Float = 0
    private var offset = SIMD3<Float>.zero
    private(set) var zoom: Float = 1
    let zoomRange: ClosedRange<Float>
    let hasSurround: Bool

    init(opening: simd_float4x4, width: Float, height: Float, buildingCenter: SIMD3<Float>, frontYaw: Float = 0, hasSurround: Bool = false) {
        self.hasSurround = hasSurround
        zoomRange = (hasSurround ? 0.05 : 0.5)...8
        frontRotation = .init(simd_quatf(angle: frontYaw * (.pi / 180), axis: [0, 1, 0]))
        self.opening = opening
        self.width = width
        self.height = height
        let back = opening.columns.2.xyz
        // Use the depth of the house on the opening ray, not the center of the terrain.
        distance = max(0, simd_dot(opening.columns.3.xyz - buildingCenter, back))
        // A 2:1 floor diamond: look down 30° from the nearest diagonal of
        // the document's front. Keep the authored center ray's initial target.
        let local = frontRotation.transpose * back
        let diagonal = SIMD3<Float>(local.x < 0 ? -1 : 1, 0, local.z < 0 ? -1 : 1)
        let horizontal = frontRotation * simd_normalize(diagonal)
        let up = SIMD3<Float>(0, 1, 0)
        let isoBack = horizontal * (sqrt(3) / 2) + up * 0.5
        let isoRight = simd_cross(up, horizontal)
        let eye = opening.columns.3.xyz + (isoBack - back) * distance
        isoDepth = (eye.y - buildingCenter.y) / isoBack.y
        isoOpening = .init(SIMD4(isoRight, 0), SIMD4(simd_cross(isoBack, isoRight), 0),
                           SIMD4(isoBack, 0), SIMD4(eye, 1))
        elevation = asin(min(1, max(-1, back.y)))
        let right = simd_cross(SIMD3<Float>(0, 1, 0), back)
        pitchAxis = simd_length(right) > 0.0001 ? simd_normalize(right) : opening.columns.0.xyz
    }

    /// New geometry refines the depth of the orbit pivot. Compensate for any
    /// rotation made while it loaded so the current eye and framing do not move.
    mutating func refinePivot(center: SIMD3<Float>) {
        let depth = max(0, simd_dot(opening.columns.3.xyz - center, opening.columns.2.xyz))
        let newIsoDepth = (isoOpening.columns.3.y - center.y) / isoOpening.columns.2.y
        if mode == .iso {
            offset += (matrix.columns.2.xyz - isoOpening.columns.2.xyz) * (isoDepth - newIsoDepth)
        } else {
            offset += (matrix.columns.2.xyz - opening.columns.2.xyz) * (distance - depth)
        }
        isoDepth = newIsoDepth
        distance = depth
    }

    var isAtOpening: Bool { mode == .iso && isoHeading == 0 && offset == .zero && zoom == 1 }

    var matrix: simd_float4x4 {
        if case let .elevation(face) = mode {
            let basis = frontRotation * face.axes
            let eye = target + basis.columns.2 * max(distance, width, height)
            return .init(SIMD4(basis.columns.0, 0), SIMD4(basis.columns.1, 0),
                         SIMD4(basis.columns.2, 0), SIMD4(eye, 1))
        }
        if mode == .iso {
            return rotated(isoOpening, heading: isoHeading, pitch: 0, depth: isoDepth)
        }
        return rotated(opening, heading: yaw, pitch: tilt, depth: distance)
    }

    private func rotated(_ base: simd_float4x4, heading: Float, pitch: Float, depth: Float) -> simd_float4x4 {
        if heading == 0 && pitch == 0 && offset == .zero { return base }
        let turn = simd_quatf(angle: heading, axis: [0, 1, 0]) * simd_quatf(angle: -pitch, axis: pitchAxis)
        let back = turn.act(base.columns.2.xyz)
        let eye = base.columns.3.xyz + offset + (back - base.columns.2.xyz) * depth
        return simd_float4x4(SIMD4(turn.act(base.columns.0.xyz), 0),
                             SIMD4(turn.act(base.columns.1.xyz), 0),
                             SIMD4(back, 0), SIMD4(eye, 1))
    }

    private var target: SIMD3<Float> {
        opening.columns.3.xyz + offset - opening.columns.2.xyz * distance
    }

    // Match the orthographic span at the pivot plane with a 60° vertical field of view.
    func viewMatrix(in size: CGSize, look: simd_quatf = .init(real: 1, imag: .zero)) -> simd_float4x4 {
        var pose = matrix
        guard mode.hasDepth else {
            // Pull back along the optical axis without changing the orthographic frame.
            // Otherwise the near plane slices through foreground hills when zooming out.
            if hasSurround && !mode.flat {
                pose.columns.3 += pose.columns.2 * min(2_000, halfHeight(in: size) * 3)
            }
            return pose
        }
        pose.columns.3 = SIMD4(target + pose.columns.2.xyz * (halfHeight(in: size) * sqrt(3)), 1)
        return mode == .gyro ? pose * simd_float4x4(look) : pose
    }

    func halfHeight(in size: CGSize) -> Float {
        max(height, width * Float(size.height / size.width)) / (2 * zoom)
    }

    mutating func turnModel(clockwise radians: Float) {
        guard mode == .iso, radians.isFinite else { return }
        // Positive camera yaw turns the model clockwise as seen from above (glTF +Y up).
        isoHeading = (isoHeading + radians).remainder(dividingBy: 2 * .pi)
    }

    mutating func orbit(yawBy heading: Float, tiltBy pitch: Float) {
        guard mode != .iso, !mode.flat else { return }
        yaw = (yaw + heading).remainder(dividingBy: 2 * .pi)
        // Include a low authored angle so the first horizontal gesture never snaps.
        tilt = min(.pi / 2 - elevation, max(min(0, .pi / 36 - elevation), tilt + pitch))
    }

    mutating func drag(_ delta: CGSize, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if !mode.hasDepth {
            reframe(from: .zero, to: CGPoint(x: delta.width, y: delta.height), factor: 1, in: size)
            return
        }
        orbit(yawBy: -.pi * Float(delta.width / size.width),
              tiltBy: .pi / 2 * Float(delta.height / size.height))
    }

    // Contacts are paired by identity, not by their position in the viewport.
    mutating func twoFingers(from a: CGPoint, _ b: CGPoint, to c: CGPoint, _ d: CGPoint, in size: CGSize) {
        let u = CGVector(dx: b.x - a.x, dy: b.y - a.y)
        let v = CGVector(dx: d.x - c.x, dy: d.y - c.y)
        let before = hypot(u.dx, u.dy), after = hypot(v.dx, v.dy)
        guard before >= 1, after >= 1 else { return }
        let angle = atan2(u.dx * v.dy - u.dy * v.dx, u.dx * v.dx + u.dy * v.dy)
        reframe(from: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2),
                to: CGPoint(x: (c.x + d.x) / 2, y: (c.y + d.y) / 2),
                factor: after / before, clockwise: Float(angle), in: size)
    }

    /// Move the world point under the old centroid to the new one, even at a zoom limit.
    mutating func reframe(from start: CGPoint, to end: CGPoint, factor: CGFloat, clockwise: Float = 0, in size: CGSize) {
        guard size.width > 0, size.height > 0, factor.isFinite, factor > 0 else { return }
        func displacement(_ point: CGPoint, _ camera: OrbitCamera) -> SIMD3<Float> {
            let scale = 2 * camera.halfHeight(in: size) / Float(size.height)
            let basis = camera.matrix
            let delta = basis.columns.0.xyz * (Float(point.x - size.width / 2) * scale)
                      + basis.columns.1.xyz * (Float(size.height / 2 - point.y) * scale)
            guard camera.mode == .iso else { return delta }
            // Intersect the touch ray with the horizontal plane through the pivot.
            // Panning must not raise the pivot or a subsequent twist will drift.
            let back = basis.columns.2.xyz
            return delta - back * (delta.y / back.y)
        }
        let anchor = displacement(start, self)
        zoom = min(zoomRange.upperBound, max(zoomRange.lowerBound, zoom * Float(factor)))
        turnModel(clockwise: clockwise)
        offset += anchor - displacement(end, self)
    }

    mutating func magnify(_ factor: Float) {
        zoom = min(zoomRange.upperBound, max(zoomRange.lowerBound, zoom * factor))
    }
}

private extension SIMD4 where Scalar == Float {
    nonisolated var xyz: SIMD3<Float> { [x, y, z] }
}
