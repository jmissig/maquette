import Foundation
import simd

@main
struct SunlightChecks {
    static func main() throws {
        let decoder = JSONDecoder()
        func table(_ step: Int = 60, _ north: Int = 0, _ elevation: Int = 10) throws -> Building.SolarTable {
            var rows = Array(repeating: [359, elevation], count: 25)
            rows[13][0] = 1
            let payload: [String: Any] = ["step": step, "north": north, "summer": rows, "winter": rows]
            return try decoder.decode(Building.SolarTable.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        for bad in [(0, 0, 10), (15, 0, 10), (60, 361, 10), (60, 0, -91)] {
            precondition((try? table(bad.0, bad.1, bad.2)) == nil)
        }
        var light = Sunlight()
        let initial = light.sample(nil)
        let registeredOvercast = light.sample(try table())
        precondition(initial.intensity == 0 && initial.fill > 0 && initial.sky == 1)
        precondition(registeredOvercast.intensity == 0 && registeredOvercast.fill == initial.fill)
        light.fraction = 0
        precondition(light.minute == 300 && light.sample(nil).direction == initial.direction)
        light.mode = .summer
        light.fraction = 0.5
        precondition(light.minute == 720 && light.sample(nil).direction.y > 0.9)
        light.fraction += 30 / 1080
        let north = light.sample(try table()).direction
        precondition(abs(north.x) < 0.0001 && north.z < -0.98)
        let west = light.sample(try table(60, 90)).direction
        precondition(west.x < -0.98 && abs(west.z) < 0.0001)
        let registered = try CommandLine.arguments.dropFirst().first.map {
            try decoder.decode(Building.SolarTable.self, from: Data(contentsOf: URL(fileURLWithPath: $0)))
        }
        for mode in [Sunlight.Mode.summer, .winter] {
            light.mode = mode
            for minute in 300...1260 {
                light.fraction = 0.5 + Double(minute - 720) / (minute <= 720 ? 840 : 1080)
                let sample = light.sample(registered)
                precondition(light.minute == minute && abs(simd_length(sample.direction) - 1) < 0.0001)
                precondition((sample.intensity > 0) == (sample.direction.y > 0))
                precondition(sample.sky > 0 && sample.fill > 0)
                if let registered, minute.isMultiple(of: registered.step) {
                    let row = (mode == .summer ? registered.summer : registered.winter)[minute / registered.step]
                    let az = atan2(sample.direction.x, -sample.direction.z) * 180 / Float.pi
                    precondition(abs((az - row[0] + (registered.north ?? 0)).remainder(dividingBy: 360)) < 0.01)
                    precondition(abs(asin(sample.direction.y) * 180 / Float.pi - row[1]) < 0.01)
                }
                if minute == 1020 {
                    precondition((sample.intensity > 0) == (mode == .summer))
                }
                if minute == 1260 { precondition(sample.intensity == 0 && sample.fill < 0.2) }
            }
        }
        print("Solar clock, direction, twilight, rotation and validation checks passed.")
    }
}
