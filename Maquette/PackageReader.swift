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
            guard file == "skybox.png" else { throw PackageIssue("Invalid skybox filename.") }
            let url = try Building.regularFile(file, in: folder)
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size <= 128 * 1024 * 1024 else { throw PackageIssue("Skybox exceeds 128 MiB.") }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard SHA256.hash(data: data).map({ ($0 < 16 ? "0" : "") + String($0, radix: 16) }).joined() == sha256 else {
                throw PackageIssue("Skybox differs from its manifest. Finish syncing or re-export.")
            }
            return data
        }
    }

    let skybox: Panorama?

    nonisolated struct Object: Decodable, Hashable {
        let node: Int
        let id: String?
        let assembly: String?
        let layers, rooms, visibleOn: [String]?
        let seasons: [Season]?
    }

    nonisolated struct Stage: Decodable {
        let id, file, sha256: String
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
    }

    let locations: [Location]?
    let cutaway: Cutaway?
    let floors: [Floor]?
    let version: Int
    let opening: Opening
    let stages: [Stage]

    // Manifest order is not a loading dependency. Defer rooms until requested.
    static let loadOrder = ["ground", "rim", "exterior", "shared", "neighborhood", "surround", "plants"]

    var openingStages: [Stage] {
        Self.loadOrder.compactMap { id in stages.first { $0.id == id } }
    }

    static func read(from folder: URL) throws -> Self {
        let url = try regularFile("manifest.json", in: folder)
        let data = try Data(contentsOf: url)
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> Self {
        let building = try JSONDecoder().decode(Self.self, from: data)
        guard building.version == 1 else { throw PackageIssue("Unsupported Maquette version \(building.version).") }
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
        for stage in building.stages {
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
                  seen.insert(stage.id).inserted, stage.file == stage.id + ".glb",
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
        try building.cutaway?.validate(in: building)
        return building
    }

    static func regularFile(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else {
            throw PackageIssue("Expected a regular file: \(name)")
        }
        return url
    }
}

nonisolated extension Building.Stage {
    // Decode the two embedded GLB chunks from the same bytes we hashed. Never
    // hand an untrusted URL or an external image/buffer reference to the loader.
    func chunks(in folder: URL) throws -> (json: Data, binary: Data) {
        let url = try Building.regularFile(file, in: folder)
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard SHA256.hash(data: data).map({ ($0 < 16 ? "0" : "") + String($0, radix: 16) }).joined() == sha256 else {
            throw PackageIssue("\(file) differs from its manifest. Finish syncing or re-export.")
        }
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
