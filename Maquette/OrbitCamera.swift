import Foundation
import simd

/// Points are measured from the top left. Camera-local up is positive Y.
nonisolated struct OrbitCamera {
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
    static let zoomRange: ClosedRange<Float> = 0.5...8

    init(opening: simd_float4x4, width: Float, height: Float, buildingCenter: SIMD3<Float>) {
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
        if yaw == 0 && tilt == 0 && offset == .zero { return opening }
        let turn = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -tilt, axis: pitchAxis)
        let back = turn.act(opening.columns.2.xyz)
        let eye = opening.columns.3.xyz + offset + (back - opening.columns.2.xyz) * distance
        return simd_float4x4(SIMD4(turn.act(opening.columns.0.xyz), 0),
                             SIMD4(turn.act(opening.columns.1.xyz), 0),
                             SIMD4(back, 0), SIMD4(eye, 1))
    }

    func halfHeight(in size: CGSize) -> Float {
        max(height, width * Float(size.height / size.width)) / (2 * zoom)
    }

    mutating func orbit(yawBy heading: Float, tiltBy pitch: Float) {
        yaw = (yaw + heading).remainder(dividingBy: 2 * .pi)
        // Include a low authored angle so the first horizontal gesture never snaps.
        tilt = min(.pi / 2 - elevation, max(min(0, .pi / 36 - elevation), tilt + pitch))
    }

    mutating func drag(_ delta: CGSize, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        orbit(yawBy: -.pi * Float(delta.width / size.width),
              tiltBy: .pi / 2 * Float(delta.height / size.height))
    }

    /// Move the world point under the old centroid to the new one, even at a zoom limit.
    mutating func reframe(from start: CGPoint, to end: CGPoint, factor: CGFloat, in size: CGSize) {
        guard size.width > 0, size.height > 0, factor.isFinite, factor > 0 else { return }
        let oldScale = 2 * halfHeight(in: size) / Float(size.height)
        zoom = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, zoom * Float(factor)))
        let newScale = 2 * halfHeight(in: size) / Float(size.height)
        let x = Float(start.x - size.width / 2) * oldScale - Float(end.x - size.width / 2) * newScale
        let y = Float(size.height / 2 - start.y) * oldScale - Float(size.height / 2 - end.y) * newScale
        let basis = matrix
        offset += basis.columns.0.xyz * x + basis.columns.1.xyz * y
    }

    mutating func magnify(_ factor: Float) {
        zoom = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, zoom * factor))
    }
}

private extension SIMD4 where Scalar == Float {
    nonisolated var xyz: SIMD3<Float> { [x, y, z] }
}
