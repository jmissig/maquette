import SwiftUI

#if os(iOS)
import UIKit

struct CameraInput: UIViewRepresentable {
    @Binding var camera: OrbitCamera
    let gyro: GyroLook
    let begin: () -> Bool
    let tap: (CGPoint) -> Void

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isMultipleTouchEnabled = true
        gyro.surface = view
        let recognizer = UITapGestureRecognizer(target: view, action: #selector(Surface.tapped(_:)))
        recognizer.cancelsTouchesInView = false
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.camera = $camera
        view.begin = begin
        view.tap = tap
    }

    // Track one contact set so a pinch can translate at the same time. Rebase when
    // fingers change instead of handing a live drag to a second recognizer.
    final class Surface: UIView {
        var camera: Binding<OrbitCamera>?
        var begin: (() -> Bool)?
        var tap: ((CGPoint) -> Void)?
        private var canTap = false
        private var previous: [CGPoint] = []

        private func points(_ event: UIEvent?) -> [CGPoint] {
            // Set iteration order can change between events, reversing a twist by 180°.
            (event?.touches(for: self) ?? []).sorted { ObjectIdentifier($0) < ObjectIdentifier($1) }.compactMap { touch in
                guard touch.phase != .ended, touch.phase != .cancelled else { return nil }
                return touch.location(in: self)
            }
        }

        @objc func tapped(_ recognizer: UITapGestureRecognizer) {
            if canTap { tap?(recognizer.location(in: self)) }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            canTap = begin?() == true && previous.isEmpty && touches.count == 1
            previous = points(event)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { previous = points(event) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { canTap = false; previous = [] }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            let next = points(event)
            // Accumulate small motions until we know this is a drag.
            if canTap, next.count == 1, previous.count == 1,
               hypot(next[0].x - previous[0].x, next[0].y - previous[0].y) < 4 { return }
            canTap = false
            defer { previous = next }
            guard previous.count == next.count else { return }
            if next.count == 1 {
                camera?.wrappedValue.drag(CGSize(width: next[0].x - previous[0].x,
                                                 height: next[0].y - previous[0].y), in: bounds.size)
            } else if next.count == 2 {
                camera?.wrappedValue.twoFingers(from: previous[0], previous[1],
                                                to: next[0], next[1], in: bounds.size)
            }
        }
    }
}
#elseif os(macOS)
import AppKit

struct CameraInput: NSViewRepresentable {
    @Binding var camera: OrbitCamera
    let gyro: GyroLook
    let begin: () -> Bool
    let tap: (CGPoint) -> Void
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.camera = $camera
        view.begin = begin
        view.tap = tap
    }

    final class Surface: NSView {
        var camera: Binding<OrbitCamera>?
        var begin: (() -> Bool)?
        var tap: ((CGPoint) -> Void)?
        private var canTap = false
        override var isFlipped: Bool { true }
        private var lastPoint: CGPoint?

        override func mouseDown(with event: NSEvent) {
            canTap = begin?() == true
            lastPoint = convert(event.locationInWindow, from: nil)
        }
        override func mouseUp(with event: NSEvent) {
            defer { lastPoint = nil; canTap = false }
            let point = convert(event.locationInWindow, from: nil)
            if canTap, let lastPoint, bounds.contains(point), hypot(point.x - lastPoint.x, point.y - lastPoint.y) < 4 {
                tap?(point)
            }
        }
        override func mouseDragged(with event: NSEvent) {
            canTap = false
            let point = convert(event.locationInWindow, from: nil)
            defer { lastPoint = point }
            guard let lastPoint else { return }
            if event.modifierFlags.contains(.shift), camera?.wrappedValue.looksInPlace != true {
                camera?.wrappedValue.reframe(from: lastPoint, to: point, factor: 1, in: bounds.size)
            } else {
                camera?.wrappedValue.drag(CGSize(width: point.x - lastPoint.x, height: point.y - lastPoint.y),
                                           in: bounds.size)
            }
        }

        override func scrollWheel(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.option)
                && camera?.wrappedValue.looksInPlace != true {
                let end = CGPoint(x: point.x + event.scrollingDeltaX, y: point.y + event.scrollingDeltaY)
                camera?.wrappedValue.reframe(from: point, to: end, factor: 1, in: bounds.size)
            } else {
                let speed: CGFloat = event.hasPreciseScrollingDeltas ? 0.01 : 0.1
                camera?.wrappedValue.reframe(from: point, to: point, factor: exp(event.scrollingDeltaY * speed),
                                              in: bounds.size)
            }
        }

        override func rotate(with event: NSEvent) {
            guard camera?.wrappedValue.mode == .iso else { return }
            let point = convert(event.locationInWindow, from: nil)
            camera?.wrappedValue.reframe(from: point, to: point, factor: 1,
                                         clockwise: -event.rotation * .pi / 180, in: bounds.size)
        }

        override func magnify(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            camera?.wrappedValue.reframe(from: point, to: point, factor: 1 + event.magnification, in: bounds.size)
        }
    }
}
#endif
