import CoreGraphics
import Foundation
import simd

nonisolated enum Elevation: String, Codable, CaseIterable {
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

nonisolated enum CameraMode: Codable, Hashable {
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
    var mode: CameraMode = .iso {
        didSet {
            // Returning to the miniature levels the pitch, not the compass heading.
            if mode == .iso { tilt = 0 }
            if mode.hasDepth { zoom = min(zoom, depthRange.upperBound) }
        }
    }
    private let frontRotation: simd_float3x3
    private let opening: simd_float4x4
    private let width: Float
    private let height: Float
    private var distance: Float
    private let elevation: Float
    private let pitchAxis: SIMD3<Float>
    private let isoOpening: simd_float4x4
    private var isoDepth: Float
    private var locationDepth: Float?
    private var namedSpan: Float?
    private var fixedEye: SIMD3<Float>?
    var looksInPlace: Bool { mode.hasDepth && fixedEye != nil }

    // In a fixed station zoom changes the lens, never the eye or the authored FOV.
    var lensFOV: Float {
        guard looksInPlace, zoom != 1 else { return verticalFOV }
        return atan(tan(verticalFOV * .pi / 360) / zoom) * 360 / .pi
    }
    private(set) var verticalFOV: Float = 60
    private var yaw: Float = 0
    private var tilt: Float = 0
    private var offset = SIMD3<Float>.zero
    private(set) var zoom: Float = 1
    private var depthRange: ClosedRange<Float>
    private static let minimumSpan: Float = 3

    func zoomRange(in size: CGSize) -> ClosedRange<Float> {
        guard mode == .iso || mode.flat else { return depthRange }
        // Before layout (e.g. restoration), keep enough zoom for either orientation.
        var span = max(width, height)
        if size.width > 0 && size.height > 0 {
            let aspect = Float(size.width / size.height)
            span = max(height * min(1, aspect), width * min(1, 1 / aspect))
        }
        // Never crop a small document's opening frame just to enforce the limit.
        return depthRange.lowerBound...max(1, span / Self.minimumSpan)
    }

    let hasSurround: Bool

    init(opening: simd_float4x4, width: Float, height: Float, buildingCenter: SIMD3<Float>, frontYaw: Float = 0, hasSurround: Bool = false) {
        self.hasSurround = hasSurround
        depthRange = (hasSurround ? 0.05 : 0.5)...8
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
        // A perspective dolly depends on the actual distance to the subject.
        // Don't move an active eye as stages arrive. Reset gets the refined pose.
        guard !mode.hasDepth else { return }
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

    /// Package coordinates are in world metres. Keep the eye fixed across viewport changes.
    mutating func visit(eye: SIMD3<Float>, target point: SIMD3<Float>, verticalFOV: Float,
                        lookInPlace: Bool = false, span: Float? = nil) {
        let back = eye - point
        let base = isoOpening.columns.2
        namedSpan = span
        mode = span == nil ? .perspective : .iso
        yaw = atan2(back.x, back.z) - atan2(base.x, base.z)
        tilt = atan2(back.y, hypot(back.x, back.z)) - .pi / 6
        zoom = 1
        locationDepth = simd_length(back)
        self.verticalFOV = verticalFOV
        fixedEye = lookInPlace ? eye : nil
        if lookInPlace {
            // Match the room lens range but always allow the authored starting view.
            let tangent = tan(verticalFOV * .pi / 360)
            depthRange = min(1, tangent / tan(85 * Float.pi / 360))...max(1, tangent / tan(25 * Float.pi / 360))
        } else {
            depthRange = (hasSurround ? 0.05 : 0.5)...8
        }
        offset += point - target
    }

    /// Interpolate in orbit coordinates: a straight eye-to-eye line could cross the house.
    nonisolated struct Flight {
        private let start, end: OrbitCamera
        private let turn, startDepth, endDepth: Float
        let duration: Float

        init?(from start: OrbitCamera, to end: OrbitCamera) {
            guard start.mode == .perspective, end.mode == .perspective,
                  !start.looksInPlace, !end.looksInPlace,
                  let a = start.locationDepth, let b = end.locationDepth else { return nil }
            self.start = start
            self.end = end
            startDepth = a
            endDepth = b
            turn = (end.yaw - start.yaw).remainder(dividingBy: 2 * .pi)
            let fromEye = start.target + start.matrix.columns.2.xyz * (a / start.zoom)
            let toEye = end.target + end.matrix.columns.2.xyz * (b / end.zoom)
            duration = min(1.4, 0.55 + 0.2 * abs(turn) + 0.003 * simd_distance(fromEye, toEye))
        }

        func camera(at seconds: Float) -> OrbitCamera {
            guard seconds > 0 else { return start }
            guard seconds < duration else { return end }
            let u = seconds / duration
            let t = u * u * (3 - 2 * u)
            var camera = start
            camera.yaw += turn * t
            camera.tilt += (end.tilt - start.tilt) * t
            camera.offset += (end.target - start.target) * t
            camera.verticalFOV += (end.verticalFOV - start.verticalFOV) * t
            camera.locationDepth = exp(log(startDepth) * (1 - t) + log(endDepth) * t)
            camera.zoom = start.zoom * pow(end.zoom / start.zoom, t)
            return camera
        }
    }

    private var pitchRange: ClosedRange<Float> {
        let lower: Float = locationDepth == nil ? -5 * .pi / 36 : -2 * .pi / 3 + 0.001
        return lower...(.pi / 3 - 0.001)
    }

    // Save camera intent, not renderer matrices or live device attitude.
    nonisolated struct Pose: Codable, Equatable {
        let mode: CameraMode
        let yaw, tilt, zoom: Float
        let target: SIMD3<Float>
        let distance, isoDepth: Float
        // An interrupted flight can have a different lens and radius than its destination.
        var locationDepth, verticalFOV: Float?
    }

    var savedPose: Pose {
        Pose(mode: mode == .gyro ? .perspective : mode, yaw: yaw, tilt: tilt, zoom: zoom,
             target: target, distance: distance, isoDepth: isoDepth,
             locationDepth: locationDepth, verticalFOV: locationDepth == nil ? nil : verticalFOV)
    }

    mutating func restore(_ pose: Pose) {
        guard pose.yaw.isFinite, pose.tilt.isFinite, pose.zoom.isFinite,
              pose.distance.isFinite, pose.isoDepth.isFinite,
              pose.zoom > 0, simd_length_squared(pose.target).isFinite else { return }
        mode = pose.mode == .gyro ? .perspective : pose.mode
        if !looksInPlace, locationDepth != nil, let depth = pose.locationDepth, depth.isFinite, depth > 0,
           let fov = pose.verticalFOV, (1...170).contains(fov) {
            locationDepth = depth
            verticalFOV = fov
        }
        yaw = pose.yaw.remainder(dividingBy: 2 * .pi)
        tilt = mode.hasDepth || namedSpan != nil ? min(pitchRange.upperBound, max(pitchRange.lowerBound, pose.tilt)) : 0
        let range = zoomRange(in: .zero)
        zoom = min(range.upperBound, max(range.lowerBound, pose.zoom))
        // The first preview only knows the terrain pivot. Start refinement
        // from the saved depths so later stages don't apply the shift twice.
        distance = pose.distance
        isoDepth = pose.isoDepth
        translate(by: pose.target - target)
    }

    var isAtOpening: Bool { mode == .iso && yaw == 0 && offset == .zero && zoom == 1 }

    var matrix: simd_float4x4 {
        if case let .elevation(face) = mode {
            let basis = frontRotation * face.axes
            let eye = target + basis.columns.2 * max(distance, width, height)
            return .init(SIMD4(basis.columns.0, 0), SIMD4(basis.columns.1, 0),
                         SIMD4(basis.columns.2, 0), SIMD4(eye, 1))
        }
        if mode == .iso || mode.hasDepth {
            return rotated(isoOpening, axis: isoOpening.columns.0.xyz, depth: isoDepth)
        }
        return rotated(opening, axis: pitchAxis, depth: distance)
    }

    private func rotated(_ base: simd_float4x4, axis: SIMD3<Float>, depth: Float) -> simd_float4x4 {
        if yaw == 0 && tilt == 0 && offset == .zero { return base }
        let turn = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -tilt, axis: axis)
        let back = turn.act(base.columns.2.xyz)
        let eye = base.columns.3.xyz + offset + (back - base.columns.2.xyz) * depth
        return simd_float4x4(SIMD4(turn.act(base.columns.0.xyz), 0),
                             SIMD4(turn.act(base.columns.1.xyz), 0),
                             SIMD4(back, 0), SIMD4(eye, 1))
    }

    var target: SIMD3<Float> {
        if mode == .iso || mode.hasDepth {
            return isoOpening.columns.3.xyz + offset - isoOpening.columns.2.xyz * isoDepth
        }
        return opening.columns.3.xyz + offset - opening.columns.2.xyz * distance
    }

    private func eyeDistance(in size: CGSize) -> Float {
        if let locationDepth { return locationDepth / zoom }
        return halfHeight(in: size) * sqrt(3)
    }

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
        pose.columns.3 = SIMD4(fixedEye ?? (target + pose.columns.2.xyz * eyeDistance(in: size)), 1)
        return mode == .gyro ? pose * simd_float4x4(look) : pose
    }

    func halfHeight(in size: CGSize) -> Float {
        if mode == .iso, let namedSpan { return namedSpan / (2 * zoom) }
        if mode.hasDepth, let locationDepth {
            return locationDepth * tan(verticalFOV * .pi / 360) / zoom
        }
        let effectiveZoom = min(zoom, zoomRange(in: size).upperBound)
        return max(height, width * Float(size.height / size.width)) / (2 * effectiveZoom)
    }

    mutating func turnModel(clockwise radians: Float) {
        guard mode == .iso, radians.isFinite else { return }
        // Positive camera yaw turns the model clockwise as seen from above (glTF +Y up).
        yaw = (yaw + radians).remainder(dividingBy: 2 * .pi)
    }

    mutating func orbit(yawBy heading: Float, tiltBy pitch: Float) {
        guard mode != .iso, !mode.flat else { return }
        yaw = (yaw + heading).remainder(dividingBy: 2 * .pi)
        if mode.hasDepth {
            // World-up orbit. Stop just short of the pole, where yaw feels like roll.
            tilt = min(pitchRange.upperBound, max(pitchRange.lowerBound, tilt + pitch))
        } else {
            // Preserve the authored reference camera for export comparisons.
            tilt = min(.pi / 2 - elevation, max(min(0, .pi / 36 - elevation), tilt + pitch))
        }
    }

    private mutating func translate(by delta: SIMD3<Float>) {
        offset += delta
        // A look camera still turns in place, now at the translated station.
        if let fixedEye { self.fixedEye = fixedEye + delta }
    }

    /// Level right/forward and world up share one speed, independent of pitch and zoom.
    mutating func walk(_ direction: SIMD2<Float>, up: Float = 0, metres: Float) {
        let axes = SIMD3(direction, up)
        guard mode == .perspective, axes != .zero, metres.isFinite, metres > 0 else { return }
        let step = simd_normalize(axes) * metres
        let right = matrix.columns.0.xyz
        let forward = simd_cross(SIMD3<Float>(0, 1, 0), right)
        translate(by: right * step.x + forward * step.y + SIMD3(0, step.z, 0))
    }

    mutating func drag(_ delta: CGSize, in size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if !mode.hasDepth {
            reframe(from: .zero, to: CGPoint(x: delta.width, y: delta.height), factor: 1, in: size)
            return
        }
        if looksInPlace {
            // Drag the image under the finger. Narrow lenses need smaller angular steps.
            let scale = 2 * tan(lensFOV * .pi / 360) / Float(size.height)
            orbit(yawBy: atan(Float(delta.width) * scale), tiltBy: -atan(Float(delta.height) * scale))
            return
        }
        let sensitivity = Float.pi / Float(max(size.width, size.height))
        orbit(yawBy: -Float(delta.width) * sensitivity, tiltBy: Float(delta.height) * sensitivity)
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
        if looksInPlace {
            magnify(Float(factor))
            return
        }
        func displacement(_ point: CGPoint, _ camera: OrbitCamera) -> SIMD3<Float> {
            let scale = 2 * camera.halfHeight(in: size) / Float(size.height)
            let basis = camera.matrix
            let x = Float(point.x - size.width / 2) * scale
            let y = Float(size.height / 2 - point.y) * scale
            let right = basis.columns.0.xyz
            if camera.mode.hasDepth {
                // Intersect the perspective ray with the horizontal plane at the
                // target. Near/above the horizon, bound the reach instead of
                // sending the pivot to infinity or behind the eye.
                let slope = y * basis.columns.1.y / camera.eyeDistance(in: size)
                let down = max(0.25, basis.columns.2.y - slope)
                let forward = simd_cross(SIMD3<Float>(0, 1, 0), right)
                return right * (x * (1 + slope / down)) + forward * (y / down)
            }
            let delta = right * x + basis.columns.1.xyz * y
            guard camera.mode == .iso else { return delta }
            // Intersect the touch ray with the horizontal plane through the pivot.
            // Panning must not raise the pivot or a subsequent twist will drift.
            let back = basis.columns.2.xyz
            guard abs(back.y) > 0.1 else { return delta }
            return delta - back * (delta.y / back.y)
        }
        let anchor = displacement(start, self)
        magnify(Float(factor), in: size)
        turnModel(clockwise: clockwise)
        offset += anchor - displacement(end, self)
    }

    mutating func magnify(_ factor: Float, in size: CGSize = .zero) {
        let range = zoomRange(in: size)
        let current = min(zoom, range.upperBound)
        zoom = min(range.upperBound, max(range.lowerBound, current * factor))
    }
}

private extension SIMD4 where Scalar == Float {
    nonisolated var xyz: SIMD3<Float> { [x, y, z] }
}
