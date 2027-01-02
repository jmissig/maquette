import CryptoKit
import Foundation
import simd

nonisolated struct PackageIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

nonisolated struct Building: Decodable {
    nonisolated struct Opening: Decodable {
        let width, height: Float
        let frontYaw: Float?
        let cameraToWorld: [[Float]]

        func transform() throws -> simd_float4x4 {
            guard (-360...360).contains(frontYaw ?? 0), width > 0, height > 0, width.isFinite, height.isFinite,
                  cameraToWorld.count == 4,
                  cameraToWorld.allSatisfy({ $0.count == 4 && $0.allSatisfy(\.isFinite) }),
                  cameraToWorld[3] == [0, 0, 0, 1] else {
                throw PackageIssue("Invalid opening camera.")
            }
            let matrix = simd_float4x4(rows: cameraToWorld.map { SIMD4<Float>($0) })
            let axes = simd_float3x3(rows: cameraToWorld.prefix(3).map { SIMD3<Float>($0.prefix(3)) })
            guard abs(simd_determinant(axes) - 1) < 0.001,
                  simd_almost_equal_elements(axes.transpose * axes, matrix_identity_float3x3, 0.001)
            else { throw PackageIssue("The camera axes must be orthonormal.") }
            return matrix
        }
    }

    nonisolated enum Season: String, Decodable { case summer, winter }

    nonisolated struct SolarTable: Decodable {
        let step: Int
        let north: Float?
        let summer, winter: [[Float]]

        init(from decoder: Decoder) throws {
            let data = try decoder.container(keyedBy: Keys.self)
            step = try data.decode(Int.self, forKey: .step)
            north = try data.decodeIfPresent(Float.self, forKey: .north)
            summer = try data.decode([[Float]].self, forKey: .summer)
            winter = try data.decode([[Float]].self, forKey: .winter)
            guard (1...60).contains(step), 1440 % step == 0, (-360...360).contains(north ?? 0),
                  [summer, winter].allSatisfy({ rows in
                      rows.count == 1440 / step + 1 && rows.allSatisfy {
                          $0.count == 2 && (0...360).contains($0[0]) && (-90...90).contains($0[1])
                      }
                  }) else { throw PackageIssue("Invalid solar table.") }
        }

        private enum Keys: CodingKey { case step, north, summer, winter }
    }

    let solar: SolarTable?

    nonisolated struct Panorama: Decodable {
        let file, sha256: String
        let centerBearing: Float
        let north: Float?

        func bytes(in folder: URL) throws -> Data {
            let data = try ModelArchive(folder).bytes(file, matching: sha256)
            return data
        }
    }

    let skybox: Panorama?

    nonisolated struct Object: Decodable, Hashable {
        let node: Int
        let section: String?
        let id: String?
        let assembly: String?
        let layers, rooms, visibleOn: [String]?
        let seasons: [Season]?
    }

    nonisolated struct Stage: Decodable {
        let id, file, sha256: String
        let resourceID: String
        let byteCount: Int
        let requires: [String]
        let replaces: String?
        let bounds: [[Float]]
        let meshNodes: Int
        let objects: [Object]?
        let isoBlockers: [[Int]]?
        let visibleOn: [String]?

        var isBuilding: Bool { ["exterior", "shared", "interior"].contains(id) }

        func includes(_ floor: Floor?) -> Bool {
            guard let visibleOn else { return true }
            return floor.map { visibleOn.contains($0.id) } ?? false
        }
    }

    nonisolated struct Floor: Decodable, Identifiable, Hashable {
        let id, label: String
        let cutY: Float?
    }

    nonisolated struct Location: Decodable, Identifiable {
        nonisolated enum Navigation: String, Decodable { case orbit, look }
        let navigation: Navigation?
        let id, label: String
        let eye, target: SIMD3<Float>
        let floor: String?
        let verticalFOV: Float?
        let projection: String?
        let span: Float?
    }

    // Compile authored assembly references to part IDs once, before loading
    // geometry. A part can move with one choice and be hidden by another.
    nonisolated struct Choice: Decodable {
        nonisolated struct Trigger: Decodable {
            let assembly, object: String?
        }
        nonisolated struct Effect: Decodable {
            let assemblies, objects: [String]?
            let translation, pivot: SIMD3<Float>?
            let yawDegrees: Float?
            let hidden: Bool?
        }
        nonisolated struct Option: Decodable {
            let id, label: String
            let effects: [Effect]

            private enum CodingKeys: CodingKey { case id, label, effects }
            fileprivate(set) var transforms: [String: simd_float4x4] = [:]
            fileprivate(set) var hidden = Set<String>()
        }
        let id, label, `default`: String
        let triggers: [Trigger]
        private(set) var options: [Option]

        private enum CodingKeys: CodingKey { case id, label, `default`, triggers, options }
        private(set) var hits = Set<String>()

        func nextOption(after current: String) -> String? {
            guard let index = options.firstIndex(where: { $0.id == current }) else { return nil }
            return options[(index + 1) % options.count].id
        }

        static func resolve(_ input: [Choice], stages: [Stage]) throws -> [Choice] {
            guard !input.isEmpty else { return [] }
            var parts = Set<String>(), groups: [String: Set<String>] = [:]
            for stage in stages where stage.isBuilding {
                for part in stage.objects ?? [] {
                    guard let id = part.id else { continue }
                    parts.insert(id)
                    if let group = part.assembly { groups[group, default: []].insert(id) }
                }
            }
            func targets(_ objects: [String], _ assemblies: [String]) throws -> Set<String> {
                var result = Set(objects)
                guard result.count == objects.count, result.isSubset(of: parts) else {
                    throw PackageIssue("Unknown or repeated choice object.")
                }
                for name in assemblies {
                    guard let group = groups[name], group.isDisjoint(with: result) else {
                        throw PackageIssue("Unknown or overlapping choice assembly.")
                    }
                    result.formUnion(group)
                }
                guard !result.isEmpty else { throw PackageIssue("Missing choice targets.") }
                return result
            }
            func named(_ value: String) -> Bool { !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            var ids = Set<String>(), triggers = Set<String>(), moved = Set<String>(), hidden = Set<String>()
            return try input.map { choice in
                var result = choice
                guard named(choice.id), named(choice.label), ids.insert(choice.id).inserted,
                      !choice.triggers.isEmpty, choice.options.count >= 2,
                      Set(choice.options.map(\.id)).count == choice.options.count,
                      choice.options.contains(where: { $0.id == choice.default }),
                      choice.options.allSatisfy({ named($0.id) && named($0.label)
                          && $0.effects.isEmpty == ($0.id == choice.default) })
                else { throw PackageIssue("Expected a unique choice with a baseline and at least one alternative.") }
                for hit in choice.triggers {
                    guard (hit.object == nil) != (hit.assembly == nil) else { throw PackageIssue("Ambiguous trigger.") }
                    let keys = try targets(hit.object.map { [$0] } ?? [], hit.assembly.map { [$0] } ?? [])
                    guard triggers.isDisjoint(with: keys) else { throw PackageIssue("Duplicate trigger.") }
                    triggers.formUnion(keys)
                    result.hits.formUnion(keys)
                }
                // Options are mutually exclusive. Only compare their combined
                // ownership with other choices, which can be active concurrently.
                var choiceMoves = Set<String>(), choiceHides = Set<String>()
                result.options = try choice.options.map { source in
                    var option = source
                    for effect in source.effects {
                        let keys = try targets(effect.objects ?? [], effect.assemblies ?? [])
                        let yaw = effect.yawDegrees ?? 0
                        let pivot = effect.pivot ?? .zero, delta = effect.translation ?? .zero
                        let moves = effect.yawDegrees != nil || effect.translation != nil
                        guard moves || effect.hidden == true, abs(yaw) <= 360,
                              simd_reduce_max(abs(pivot)) <= 1e6, simd_reduce_max(abs(delta)) <= 1e6
                        else { throw PackageIssue("Invalid choice effect.") }
                        if moves {
                            guard keys.allSatisfy({ option.transforms[$0] == nil }) else { throw PackageIssue("Conflicting placements.") }
                            choiceMoves.formUnion(keys)
                            var matrix = simd_float4x4(simd_quatf(angle: yaw * .pi / 180, axis: [0, 1, 0]))
                            matrix.columns.3 = SIMD4(pivot + delta, 1) - matrix * SIMD4(pivot, 0)
                            for key in keys { option.transforms[key] = matrix }
                        }
                        if effect.hidden == true {
                            guard option.hidden.isDisjoint(with: keys) else { throw PackageIssue("Conflicting visibility.") }
                            choiceHides.formUnion(keys)
                            option.hidden.formUnion(keys)
                        }
                    }
                    return option
                }
                guard moved.isDisjoint(with: choiceMoves), hidden.isDisjoint(with: choiceHides) else {
                    throw PackageIssue("Conflicting effects across choices.")
                }
                moved.formUnion(choiceMoves)
                hidden.formUnion(choiceHides)
                guard hidden.isDisjoint(with: triggers) else { throw PackageIssue("A choice cannot hide a trigger.") }
                return result
            }
        }
    }

    private(set) var choices: [Choice]?
    let locations: [Location]?
    let cutaway: Cutaway?
    let floors: [Floor]?
    let version: Int
    let preview: String?
    let opening: Opening
    let stages: [Stage]

    // Manifest order is not a loading dependency. Defer rooms until requested.
    static let loadOrder = ["ground", "rim", "exterior", "shared", "neighborhood", "surround", "plants"]

    var openingStages: [Stage] {
        Self.loadOrder.flatMap { id in stages.filter { $0.id == id } }
    }

    static func read(from folder: URL) throws -> Self {
        try decode(ModelArchive(folder).model().data)
    }

    static func decode(_ data: Data) throws -> Self {
        var building = try JSONDecoder().decode(Self.self, from: data)
        guard building.version == 2 else { throw PackageIssue("Unsupported Maquette version \(building.version).") }
        _ = try building.opening.transform()
        if let sky = building.skybox {
            guard (0..<360).contains(sky.centerBearing), (-360...360).contains(sky.north ?? 0),
                  building.solar == nil || sky.north == nil || sky.north == (building.solar?.north ?? 0)
            else { throw PackageIssue("Invalid skybox bearing or conflicting solar north.") }
        }
        if let floors = building.floors {
            var ids = Set<String>()
            for (index, floor) in floors.enumerated() {
                guard !floor.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !floor.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      ids.insert(floor.id).inserted,
                      index == 0 ? floor.cutY == nil : floor.cutY?.isFinite == true else {
                    throw PackageIssue("Expected unique floors, starting with an uncut view.")
                }
            }
        }
        var seen = Set<String>()
        var objectIDs = Set<String>()
        let floorIDs = Set((building.floors ?? []).map(\.id))
        var locationIDs = Set<String>()
        for location in building.locations ?? [] {
            switch location.projection ?? "perspective" {
            case "orthographic":
                guard let span = location.span, span > 0, span.isFinite, location.verticalFOV == nil,
                      location.navigation != .look else { throw PackageIssue("Invalid orthographic view.") }
            case "perspective":
                guard location.span == nil else { throw PackageIssue("Unexpected orthographic span.") }
            default: throw PackageIssue("Unknown camera projection.")
            }
            let ray = location.eye - location.target
            guard !location.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !location.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  locationIDs.insert(location.id).inserted,
                  location.floor.map(floorIDs.contains) ?? true,
                  (1...170).contains(location.verticalFOV ?? 60),
                  simd_length(ray).isFinite, simd_length(ray) > 0.05,
                  simd_length(SIMD2(ray.x, ray.z)) > 0.001 * simd_length(ray)
            else { throw PackageIssue("Invalid saved camera location.") }
        }
        let order = Self.loadOrder + ["interior"]
        var kinds = [String: String]()
        for item in building.stages {
            guard kinds.updateValue(item.id, forKey: item.resourceID) == nil,
                  item.file == "geometry/\(item.resourceID).glb",
                  item.bounds.count == 2, item.bounds.allSatisfy({ $0.count == 3 && $0.allSatisfy(\.isFinite) }),
                  zip(item.bounds[0], item.bounds[1]).allSatisfy({ $0 <= $1 })
            else { throw PackageIssue("Invalid resource identity or bounds.") }
        }
        let outer = building.stages.first { $0.id == "exterior" }?.resourceID
        for stage in building.stages {
            guard let rank = order.firstIndex(of: stage.id),
                  stage.requires.allSatisfy({ key in
                      guard let kind = kinds[key], let dependency = order.firstIndex(of: kind) else { return false }
                      return dependency < rank
                  }),
                  stage.id != "rim" || stage.requires.contains(where: { kinds[$0] == "ground" }),
                  stage.replaces == (stage.id == "interior" ? outer : nil),
                  !["interior", "exterior"].contains(stage.id) || !seen.contains(stage.id)
            else { throw PackageIssue("Invalid dependency or shell replacement.") }
            seen.insert(stage.id)
            if let groups = stage.isoBlockers {
                var nodes = Set<Int>()
                guard ["plants", "neighborhood"].contains(stage.id), !groups.isEmpty,
                      groups.allSatisfy({ group in
                          !group.isEmpty && group.allSatisfy { $0 >= 0 && nodes.insert($0).inserted }
                      }) else { throw PackageIssue("Invalid Iso scenery groups.") }
            }
            if let membership = stage.visibleOn {
                guard !stage.isBuilding, !membership.isEmpty, Set(membership).count == membership.count,
                      floorIDs.isSuperset(of: membership) else {
                    throw PackageIssue("Invalid site stage floor membership.")
                }
            }
            var mapped = Set<Int>()
            for object in stage.objects ?? [] {
                if stage.isBuilding {
                    guard object.section == (object.visibleOn == nil ? "slice" : "whole") else {
                        throw PackageIssue("Invalid building section rule.")
                    }
                } else if object.section != nil { throw PackageIssue("Site geometry cannot be sectioned.") }
                if let seasons = object.seasons, seasons.isEmpty || Set(seasons).count != seasons.count {
                    throw PackageIssue("Invalid seasonal membership.")
                }
                let tags = [object.layers, object.rooms, object.visibleOn].compactMap { $0 }
                if let id = object.id {
                    guard objectIDs.insert(id).inserted else { throw PackageIssue("Duplicate object ID.") }
                } else if stage.isBuilding || object.visibleOn == nil || object.assembly != nil
                            || object.layers != nil || object.rooms != nil || object.seasons != nil {
                    throw PackageIssue("Only site visibility records may omit an object ID.")
                }
                if !stage.isBuilding, object.visibleOn?.isEmpty == true {
                    throw PackageIssue("Empty site object floor membership.")
                }
                let names = [object.id, object.assembly].compactMap { $0 } + tags.flatMap { $0 }
                guard names.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                      object.node >= 0, mapped.insert(object.node).inserted,
                      tags.allSatisfy({ Set($0).count == $0.count }),
                      floorIDs.isSuperset(of: object.visibleOn ?? []) else {
                    throw PackageIssue("Invalid or duplicate object metadata.")
                }
            }
            guard Self.loadOrder.contains(stage.id) || stage.id == "interior",
                  stage.file.hasPrefix("geometry/"),
                  stage.meshNodes > 0, stage.sha256.utf8.count == 64,
                  stage.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
            else { throw PackageIssue("Invalid or duplicate building stage.") }
        }
        guard !seen.isDisjoint(with: ["exterior", "shared"]) else {
            throw PackageIssue("No geometry for the opening view.")
        }
        if seen.contains("rim") && !seen.contains("ground") {
            throw PackageIssue("A display rim needs local ground.")
        }
        if let choices = building.choices { building.choices = try Choice.resolve(choices, stages: building.stages) }
        try building.cutaway?.validate(in: building)
        return building
    }


}

nonisolated extension Building.Stage {
    // Decode the two embedded GLB chunks from the same bytes we hashed. Never
    // hand an untrusted URL or an external image/buffer reference to the loader.
    func chunks(in folder: URL, progress: (@Sendable (Double) -> Void)? = nil) throws -> (json: Data, binary: Data) {
        let data = try ModelArchive(folder).bytes(file, matching: sha256, progress: progress)
        func word(_ index: Int) -> Int {
            data[index..<(index + 4)].reversed().reduce(0) { ($0 << 8) | Int($1) }
        }
        let malformed = PackageIssue("Invalid embedded model: \(file)")
        guard data.count >= 28, word(0) == 0x46546c67, word(4) == 2,
              word(8) == data.count, word(16) == 0x4e4f534a else { throw malformed }
        let end = 20 + word(12)
        guard end.isMultiple(of: 4), end + 8 < data.count, word(end + 4) == 0x004e4942,
              word(end) == data.count - end - 8 else { throw malformed }
        let json = data.subdata(in: 20..<end)
        guard let doc = try JSONSerialization.jsonObject(with: json) as? [String: Any],
              let buffers = doc["buffers"] as? [[String: Any]], buffers.count == 1,
              buffers[0]["uri"] == nil,
              let nodes = doc["nodes"] as? [[String: Any]],
              nodes.count(where: { $0["mesh"] != nil }) == meshNodes else { throw malformed }
        for object in objects ?? [] {
            guard nodes.indices.contains(object.node), nodes[object.node]["mesh"] != nil else { throw malformed }
        }
        if let images = doc["images"] {
            guard let records = images as? [[String: Any]],
                  records.allSatisfy({ $0["uri"] == nil && $0["bufferView"] != nil })
            else { throw PackageIssue("Only embedded textures are supported.") }
        }
        return (json, data.subdata(in: (end + 8)..<data.count))
    }
}
