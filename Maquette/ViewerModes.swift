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
        HStack(spacing: 0) {
            option(.iso, "Isometric", "cube")
            Menu {
                ForEach(Elevation.allCases, id: \.self) { face in
                    Button {
                        mode = .elevation(face)
                    } label: {
                        if mode == .elevation(face) {
                            Label(face.rawValue, systemImage: "checkmark")
                        } else {
                            Text(face.rawValue)
                        }
                    }
                }
            } label: {
                HStack(spacing: 2) {
                    Text("2D").font(.callout.weight(.semibold))
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .frame(width: 52, height: 44)
                .background(mode.flat ? Color.accentColor : .clear, in: .capsule)
                .foregroundStyle(mode.flat ? Color.black : .primary)
                .contentShape(.capsule)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .accessibilityLabel("2D view")
            .accessibilityValue(faceName)
            .accessibilityAddTraits(mode.flat ? .isSelected : [])
            .help("2D plans and elevations")
            option(.perspective, "Perspective", "perspective")
            #if os(iOS)
            option(.gyro, "Gyroscope", "gyroscope").disabled(!gyroAvailable)
            #endif
        }
        .buttonStyle(.plain)
        .padding(4)
        .glassEffect()
        .accessibilityElement(children: .contain)
    }

    private var faceName: String {
        if case let .elevation(face) = mode { return face.rawValue }
        return ""
    }

    private func option(_ value: CameraMode, _ title: LocalizedStringKey, _ symbol: String) -> some View {
        Button {
            mode = value
        } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 46, height: 44)
                .background(mode == value ? Color.accentColor : .clear, in: .capsule)
                .foregroundStyle(mode == value ? Color.black : .primary)
                .contentShape(.capsule)
        }
        .accessibilityAddTraits(mode == value ? .isSelected : [])
        .help(Text(title))
    }
}

struct FloorSelector: View {
    let floors: [Building.Floor]
    @Binding var selected: Building.Floor

    var body: some View {
        ViewThatFits(in: [.vertical, .horizontal]) {
            VStack(spacing: 0) {
                ForEach(floors) { floor in
                    Button {
                        selected = floor
                    } label: {
                        Text(floor.label)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(floor == selected ? Color.black : .primary)
                            .background(floor == selected ? Color.accentColor : .clear, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .accessibilityLabel("Floor: \(floor.label)")
                    .accessibilityAddTraits(floor == selected ? .isSelected : [])
                }
            }
            .fixedSize()
            .padding(4)
            .glassEffect()
            .buttonStyle(.plain)
            Menu {
                Picker("Floor", selection: $selected) {
                    ForEach(floors) { Text($0.label).tag($0) }
                }
            } label: {
                Label(selected.label, systemImage: "square.3.layers.3d")
                    .lineLimit(1)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.glass)
            .accessibilityLabel("Floor")
            .accessibilityValue(selected.label)
        }
    }
}
