import GeometryLite3D
import SceneSprockets
import SwiftUI
import simd

extension OrbitCamera {
    func projection(in size: CGSize) -> SceneSprockets.Camera {
        if mode.hasDepth {
            return .perspective(fieldOfView: .degrees(verticalFOV), zClip: hasSurround ? 0.05...5_000 : 0.01...1_000)
        }
        if hasSurround && !mode.flat {
            return .orthographic(halfHeight: halfHeight(in: size), zClip: 0.01...5_000)
        }
        return .orthographic(halfHeight: halfHeight(in: size))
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
    }
}

struct ElevationPicker: View {
    @Binding var mode: CameraMode

    var body: some View {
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
    enum Choice: Hashable {
        case floor(Building.Floor)
        case locations
    }
    @Binding var selected: Choice
    let hasLocations: Bool
    let usesMenu: Bool

    var body: some View {
        if usesMenu {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }

    private var picker: some View {
        Picker("Floor", selection: $selected) {
            ForEach(floors) { Text($0.label).tag(Choice.floor($0)) }
            if hasLocations {
                Label("Saved Cameras", systemImage: "camera")
                    .labelStyle(.iconOnly)
                    .tag(Choice.locations)
            }
        }
    }
}
