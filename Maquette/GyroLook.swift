import Observation
import simd
#if os(iOS)
import CoreMotion
import UIKit
#endif

/// Measure relative to the orientation at entry, not magnetic north.
@Observable final class GyroLook {
    private(set) var rotation = simd_quatf(real: 1, imag: .zero)

    #if os(iOS)
    private let motion = CMMotionManager()
    @ObservationIgnored weak var surface: UIView?
    var available: Bool { motion.isDeviceMotionAvailable }

    func track() async {
        guard available else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 60
        motion.startDeviceMotionUpdates()
        defer {
            motion.stopDeviceMotionUpdates()
            rotation = .init(real: 1, imag: .zero)
        }
        var reference: simd_quatf?
        var orientation: UIInterfaceOrientation = .unknown
        while !Task.isCancelled {
            if let q = motion.deviceMotion?.attitude.quaternion,
               let current = surface?.window?.windowScene?.effectiveGeometry.interfaceOrientation {
                let roll: Float = switch current {
                case .landscapeLeft: .pi / 2
                case .landscapeRight: -.pi / 2
                case .portraitUpsideDown: .pi
                default: 0
                }
                let device = simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))
                let screen = device * simd_quatf(angle: roll, axis: [0, 0, 1])
                if current != orientation || reference == nil {
                    reference = screen
                    orientation = current
                }
                if let reference {
                    let next = (reference.inverse * screen).normalized
                    // Ignore stationary sensor noise so full shading can return.
                    if abs(simd_dot(next.vector, rotation.vector)) < 0.9999995 { rotation = next }
                }
            }
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
        }
    }
    #else
    var available: Bool { false }
    func track() async {}
    #endif
}
