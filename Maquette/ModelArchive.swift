import CryptoKit
import Foundation
import ZIPFoundation

// No archive handle survives a coordinated read. Recheck the selected resource
// against the original model digest even after a provider replaces the document.
nonisolated struct ModelArchive {
    private typealias JSON = [String: Any]
    private let archive: Archive
    private let entries: [String: Entry]
    private static let limits = ["manifest.json": 1, "model.json": 32,
                                 "preview.jpg": 8, "environment/skybox.png": 128]
    static let roles = ["grade":"ground", "edge":"rim", "structure":"shared",
                        "outerShell":"exterior", "cutShell":"interior",
                        "context":"neighborhood", "vegetation":"plants", "terrain":"surround"]

    init(_ url: URL) throws {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw PackageIssue("This is an older package. Open the single-file Maquette export.")
        }
        let source = try Archive(url: url, accessMode: .read)
        var table: [String: Entry] = [:]
        for entry in source {
            let name = entry.path
            let limit = Self.limits[name] ?? 512
            guard table.count < 257, table[name] == nil, entry.type == .file,
                  Self.limits[name] != nil || name.wholeMatch(of: /geometry\/[a-z][a-z0-9-]{0,63}\.glb/) != nil,
                  entry.uncompressedSize > 0, entry.uncompressedSize <= UInt64(limit * 1048576)
            else { throw PackageIssue("Invalid, repeated or oversized archive entry.") }
            table[name] = entry
        }
        // Our writer emits single-volume classic ZIP with no trailing comment.
        // The library iterator can stop early without throwing.
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let length = try handle.seekToEnd()
        guard length >= 22 else { throw PackageIssue("Missing ZIP directory.") }
        try handle.seek(toOffset: length - 22)
        guard let tail = try handle.read(upToCount: 22), tail.count == 22,
              tail.prefix(8).elementsEqual([80,75,5,6,0,0,0,0]),
              tail[20] == 0, tail[21] == 0,
              Int(tail[8]) + 256 * Int(tail[9]) == table.count,
              Int(tail[10]) + 256 * Int(tail[11]) == table.count
        else { throw PackageIssue("Incomplete ZIP directory.") }
        archive = source
        entries = table
    }

    func bytes(_ name: String, matching digest: String? = nil,
               progress: (@Sendable (Double) -> Void)? = nil) throws -> Data {
        guard let entry = entries[name] else { throw PackageIssue("Missing \(name).") }
        let size = Int(entry.uncompressedSize)
        var data = Data()
        data.reserveCapacity(size)
        var lastReported = 0
        let crc = try archive.extract(entry, bufferSize: 262144) { chunk in
            try Task.checkCancellation()
            guard chunk.count <= size - data.count else { throw PackageIssue("Oversized \(name).") }
            data.append(chunk)
            if let progress, data.count - lastReported >= max(262144, size / 50) {
                lastReported = data.count
                progress(Double(data.count) / Double(size))
            }
        }
        guard data.count == size, crc == entry.checksum else { throw PackageIssue("Incomplete \(name).") }
        if let digest, SHA256.hash(data: data).map({ ($0 < 16 ? "0" : "") + String($0, radix: 16) }).joined() != digest {
            throw PackageIssue("\(name) changed or is incomplete. Reopen the model.")
        }
        progress?(1)
        return data
    }

    // Translate document vocabulary into the renderer's transient scene descriptors.
    func model() throws -> (data: Data, revision: Data) {
        let invalid = PackageIssue("Invalid Maquette 2 inventory or model.")
        guard let index = try JSONSerialization.jsonObject(with: bytes("manifest.json")) as? JSON,
              index["version"] as? Int == 2, let id = index["documentID"] as? String,
              UUID(uuidString: id) != nil, let title = index["title"] as? String, !title.isEmpty,
              let inventory = index["resources"] as? [String: JSON],
              Set(inventory.keys) == Set(entries.keys).subtracting(["manifest.json"]),
              let revision = index["revision"] as? String,
              inventory["model.json"]?["sha256"] as? String == revision else { throw invalid }
        for (name, info) in inventory {
            guard let count = info["bytes"] as? Int, count > 0,
                  entries[name]?.uncompressedSize == UInt64(count) else { throw invalid }
        }
        let raw = try bytes("model.json", matching: revision)
        guard var model = try JSONSerialization.jsonObject(with: raw) as? JSON,
              model["documentID"] as? String == id,
              let frame = model["frame"] as? JSON, let north = frame["north"] as? Double,
              (-360...360).contains(north), let front = frame["frontYaw"] as? Double,
              frame["origin"] as? [Double] == [0,0,0],
              let indexFrame = index["frame"] as? JSON, NSDictionary(dictionary: frame).isEqual(to: indexFrame),
              var opening = model["opening"] as? JSON, let camera = index["opening"] as? JSON,
              NSDictionary(dictionary: opening).isEqual(to: camera),
              var stages = model.removeValue(forKey: "geometry") as? [JSON] else { throw invalid }
        opening["frontYaw"] = front
        model["opening"] = opening
        var names: Set<String> = ["model.json"]
        func bind(_ name: String, _ value: Any?) throws {
            guard let sha = value as? String, sha.wholeMatch(of: /[0-9a-f]{64}/) != nil,
                  names.insert(name).inserted, inventory[name]?["sha256"] as? String == sha else { throw invalid }
        }
        if let preview = model["preview"] { try bind("preview.jpg", preview) }
        if var solar = model["solar"] as? JSON {
            solar["north"] = north
            model["solar"] = solar
        }
        if var sky = model["skybox"] as? JSON {
            try bind("environment/skybox.png", sky["sha256"])
            sky["file"] = "environment/skybox.png"
            sky["north"] = north
            model["skybox"] = sky
        }
        for i in stages.indices {
            guard let key = stages[i]["id"] as? String, let role = stages[i]["role"] as? String,
                  let kind = Self.roles[role] else { throw invalid }
            let path = "geometry/\(key).glb"
            try bind(path, stages[i]["sha256"])
            stages[i]["resourceID"] = key
            stages[i]["file"] = path
            stages[i]["byteCount"] = inventory[path]?["bytes"]
            stages[i]["id"] = kind
            stages[i]["visibleOn"] = stages[i]["floors"]
            if var objects = stages[i]["objects"] as? [JSON] {
                for j in objects.indices { objects[j]["visibleOn"] = objects[j]["floors"] }
                stages[i]["objects"] = objects
            }
        }
        guard names == Set(inventory.keys) else { throw invalid }
        model["stages"] = stages
        model["version"] = 2
        return (try JSONSerialization.data(withJSONObject: model), Data(revision.utf8))
    }
}
