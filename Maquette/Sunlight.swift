import Foundation
import simd

/// The clock belongs to the model, never to the device's date or time zone.
nonisolated struct Sunlight: Equatable {
    enum Mode: String, CaseIterable {
        case overcast, summer, winter

        var season: Building.Season { self == .winter ? .winter : .summer }
    }

    var mode: Mode = .overcast
    private(set) var minute = 720

    // Clock noon is the midpoint, despite the unequal morning and afternoon.
    var fraction: Double {
        get { 0.5 + Double(minute - 720) / (minute <= 720 ? 840 : 1080) }
        set {
            guard newValue.isFinite else { return }
            let t = min(1, max(0, newValue)) - 0.5
            minute = 720 + Int((t * (t <= 0 ? 840 : 1080)).rounded())
        }
    }

    struct Sample {
        let direction: SIMD3<Float>
        let intensity, fill, sky: Float
    }

    func sample(_ table: Building.SolarTable?) -> Sample {
        guard mode != .overcast else {
            // Broad sky illumination only. Keep the sun node dark, as at night.
            return Sample(direction: [0, 1, 0], intensity: 0, fill: 2.05, sky: 1)
        }
        let direction: SIMD3<Float>
        if let table {
            let points = mode == .summer ? table.summer : table.winter
            let i = minute / table.step
            let t = Float(minute % table.step) / Float(table.step)
            // Interpolate unit vectors, not azimuths across the north discontinuity.
            func vector(_ pair: [Float]) -> SIMD3<Float> {
                let a = (pair[0] - (table.north ?? 0)) * .pi / 180
                let e = pair[1] * .pi / 180
                return SIMD3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))
            }
            let a = vector(points[i]), b = vector(points[i + 1])
            let blend = a + (b - a) * t
            direction = simd_length_squared(blend) > 0.00001 ? simd_normalize(blend) : a
        } else {
            // Illustrative mid-latitude solstices for unregistered documents.
            let latitude = Float.pi * 40 / 180
            let declination = Float.pi * (mode == .summer ? 23.44 : -23.44) / 180
            let hour = Float(minute - (mode == .summer ? 780 : 720)) * .pi / 720
            let meridian = cos(declination) * cos(hour)
            direction = SIMD3(-cos(declination) * sin(hour),
                              sin(latitude) * sin(declination) + cos(latitude) * meridian,
                              sin(latitude) * meridian - cos(latitude) * sin(declination))
        }
        func twilight(_ high: Float) -> Float {
            let t = min(1, max(0, (direction.y + 0.12) / (high + 0.12)))
            return t * t * (3 - 2 * t)
        }
        return Sample(direction: direction, intensity: 2.85 * min(1, max(0, direction.y * 8)),
                      fill: 0.16 + 0.66 * twilight(0.48), sky: 0.12 + 0.88 * twilight(0.32))
    }
}
