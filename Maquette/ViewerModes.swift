import SceneSprockets
import SwiftUI
import simd

extension OrbitCamera {
    func projection(in size: CGSize) -> SceneSprockets.Camera {
        if hasSurround && !mode.flat {
            return mode.hasDepth ? .perspective(zClip: 0.05...5_000)
                : .orthographic(halfHeight: halfHeight(in: size), zClip: 0.01...5_000)
        }
        return mode.hasDepth ? .perspective() : .orthographic(halfHeight: halfHeight(in: size))
    }
}

struct ViewerModes: View {
    @Binding var mode: CameraMode
    let gyroAvailable: Bool

    var body: some View {
        Picker("Camera mode", selection: $mode) {
            Image(systemName: "cube").accessibilityLabel("Isometric").tag(CameraMode.iso)
            Text("2D").tag(mode.flat ? mode : .elevation(.overhead))
            Image(systemName: "perspective").accessibilityLabel("Perspective").tag(CameraMode.perspective)
            #if os(iOS)
            if gyroAvailable {
                Image(systemName: "gyroscope").accessibilityLabel("Gyroscope").tag(CameraMode.gyro)
            }
            #endif
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()

        if mode.flat {
            Picker("2D view", selection: $mode) {
                ForEach(Elevation.allCases, id: \.self) { face in
                    Text(face.rawValue).tag(CameraMode.elevation(face))
                }
            }
            .pickerStyle(.menu)
        }
    }
}

struct FloorSelector: View {
    let floors: [Building.Floor]
    @Binding var selected: Building.Floor
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        if compact || floors.count > 5 {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }

    private var picker: some View {
        Picker("Floor", selection: $selected) {
            ForEach(floors) { Text($0.label).tag($0) }
        }
    }
}
