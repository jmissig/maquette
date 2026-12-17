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

nonisolated enum CameraMode: Equatable {
    case iso, elevation(Elevation), perspective, gyro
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
        elevation = asin(min(1, max(-1, back.y)))
        let right = simd_cross(SIMD3<Float>(0, 1, 0), back)
        pitchAxis = simd_length(right) > 0.0001 ? simd_normalize(right) : opening.columns.0.xyz
    }

    /// New geometry refines the depth of the orbit pivot. Compensate for any
    /// rotation made while it loaded so the current eye and framing do not move.
    mutating func refinePivot(center: SIMD3<Float>) {
        let depth = max(0, simd_dot(opening.columns.3.xyz - center, opening.columns.2.xyz))
        offset += (matrix.columns.2.xyz - opening.columns.2.xyz) * (distance - depth)
        distance = depth
    }

    var isAtOpening: Bool { yaw == 0 && tilt == 0 && offset == .zero && zoom == 1 }

    var matrix: simd_float4x4 {
        if case let .elevation(face) = mode {
            let basis = frontRotation * face.axes
            let eye = target + basis.columns.2 * max(distance, width, height)
            return .init(SIMD4(basis.columns.0, 0), SIMD4(basis.columns.1, 0),
                         SIMD4(basis.columns.2, 0), SIMD4(eye, 1))
        }
        if yaw == 0 && tilt == 0 && offset == .zero { return opening }
        let turn = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -tilt, axis: pitchAxis)
        let back = turn.act(opening.columns.2.xyz)
        let eye = opening.columns.3.xyz + offset + (back - opening.columns.2.xyz) * distance
        return simd_float4x4(SIMD4(turn.act(opening.columns.0.xyz), 0),
                             SIMD4(turn.act(opening.columns.1.xyz), 0),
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

    mutating func orbit(yawBy heading: Float, tiltBy pitch: Float) {
        guard !mode.flat else { return }
        yaw = (yaw + heading).remainder(dividingBy: 2 * .pi)
        // Include a low authored angle so the first horizontal gesture never snaps.
        tilt = min(.pi / 2 - elevation, max(min(0, .pi / 36 - elevation), tilt + pitch))
    }

    mutating func drag(_ delta: CGSize, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if mode.flat {
            reframe(from: .zero, to: CGPoint(x: delta.width, y: delta.height), factor: 1, in: size)
            return
        }
        orbit(yawBy: -.pi * Float(delta.width / size.width),
              tiltBy: .pi / 2 * Float(delta.height / size.height))
    }

    /// Move the world point under the old centroid to the new one, even at a zoom limit.
    mutating func reframe(from start: CGPoint, to end: CGPoint, factor: CGFloat, in size: CGSize) {
        guard size.width > 0, size.height > 0, factor.isFinite, factor > 0 else { return }
        let oldScale = 2 * halfHeight(in: size) / Float(size.height)
        zoom = min(zoomRange.upperBound, max(zoomRange.lowerBound, zoom * Float(factor)))
        let newScale = 2 * halfHeight(in: size) / Float(size.height)
        let x = Float(start.x - size.width / 2) * oldScale - Float(end.x - size.width / 2) * newScale
        let y = Float(size.height / 2 - start.y) * oldScale - Float(size.height / 2 - end.y) * newScale
        let basis = matrix
        offset += basis.columns.0.xyz * x + basis.columns.1.xyz * y
    }

    mutating func magnify(_ factor: Float) {
        zoom = min(zoomRange.upperBound, max(zoomRange.lowerBound, zoom * factor))
    }
}

private extension SIMD4 where Scalar == Float {
    nonisolated var xyz: SIMD3<Float> { [x, y, z] }
}
