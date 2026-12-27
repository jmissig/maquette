import Foundation
import simd

// Compile alongside PackageReader.swift and Cutaway.swift; no renderer or private assets needed.
@main
struct ReaderChecks {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let camera = [[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]
        let stage: [String: Any] = [
            "id": "shared", "file": "shared.glb", "meshNodes": 1, "sha256": String(repeating: "0", count: 64)
        ]
        func read(version: Int = 1, pose: [[Int]] = camera, stages: [[String: Any]] = [stage],
                  floors: [[String: Any]]? = nil, locations: [[String: Any]]? = nil, choices: [[String: Any]]? = nil) throws -> Building {
            var manifest: [String: Any] = [
                "version": version, "opening": ["width": 4, "height": 3, "cameraToWorld": pose] as [String: Any],
                "stages": stages
            ]
            manifest["floors"] = floors
            manifest["locations"] = locations
            manifest["choices"] = choices
            try JSONSerialization.data(withJSONObject: manifest).write(to: root.appendingPathComponent("manifest.json"))
            return try Building.read(from: root)
        }
        func reject<T>(_ name: String, _ attempt: @autoclosure () throws -> T) {
            do { _ = try attempt() } catch { print("Rejected:", name); return }
            fatalError("Accepted invalid input: \(name)")
        }
        var tagged = stage
        let part: [String: Any] = ["id": "pad", "node": 0, "assembly": "sofa", "layers": ["furniture"]]
        tagged["objects"] = [part]
        let baseline: [String: Any] = ["id": "a", "label": "A", "effects": []]
        let move: [String: Any] = ["assemblies": ["sofa"], "yawDegrees": 90, "pivot": [1, 0, 0], "translation": [0, 0, 2]]
        func choice(_ effects: [[String: Any]]) -> [String: Any] {
            ["id": "layout", "label": "Layout", "default": "a", "triggers": [["object": "pad"]],
             "options": [baseline, ["id": "b", "label": "B", "effects": effects]]]
        }
        let valid = try read(stages: [tagged], choices: [choice([move])])
        let toggle = valid.choices![0]
        precondition(toggle.nextOption(after: "a") == "b" && toggle.nextOption(after: "b") == "a")
        let matrix = toggle.options[1].transforms["pad"]!
        let q = matrix * SIMD4<Float>(2, 0, 0, 1)
        precondition(abs(q.x - 1) < 0.0001 && abs(q.z - 1) < 0.0001)
        let side: [String: Any] = ["id": "b", "label": "B", "effects": [move]]
        let center: [String: Any] = ["id": "c", "label": "C", "effects": [
            ["objects": ["pad"], "translation": [3, 0, 0]] as [String: Any]
        ]]
        var layout = choice([move])
        layout["options"] = [side, baseline, center]
        let cycle = try read(stages: [tagged], choices: [layout]).choices![0]
        precondition(cycle.nextOption(after: cycle.default) == "c")
        precondition(cycle.nextOption(after: "c") == "b" && cycle.nextOption(after: "b") == "a")
        precondition(cycle.options[0].transforms["pad"] == matrix && cycle.options[1].transforms.isEmpty)
        precondition(cycle.options[2].transforms["pad"]?.columns.3 == SIMD4<Float>(3, 0, 0, 1))
        var competing = choice([move])
        competing["id"] = "competing"
        competing["triggers"] = [["object": "switch"]]
        var multiple = tagged
        multiple["objects"] = [part, ["node": 1, "id": "switch"]]
        reject("competing choices", try read(stages: [multiple], choices: [layout, competing]))
        for invalid in [[baseline], [baseline, side, side], [side, center]] {
            layout["options"] = invalid
            reject("invalid option list", try read(stages: [tagged], choices: [layout]))
        }
        reject("overlapping choices", try read(stages: [tagged], choices: [choice([move, move])]))
        reject("unknown target", try read(stages: [tagged], choices: [choice([["objects": ["other"], "hidden": true]])]))
        reject("hidden trigger", try read(stages: [tagged], choices: [choice([["objects": ["pad"], "hidden": true]])]))
        let room = try read(stages: [tagged])
        precondition(room.stages.first?.objects?.first?.assembly == "sofa")
        for bad in [["node": -1], ["id": " "], ["layers": ["a", "a"]], ["visibleOn": ["missing"]],
                    ["seasons": ["spring"]], ["seasons": ["winter", "winter"]], ["seasons": []]] as [[String: Any]] {
            tagged["objects"] = [part.merging(bad) { _, new in new }]
            reject("invalid object", try read(stages: [tagged]))
        }
        tagged["objects"] = [part, part]
        reject("duplicate mapping", try read(stages: [tagged]))
        var ground = stage
        ground["id"] = "ground"
        ground["file"] = "ground.glb"
        let site = try read(stages: [ground, stage])
        precondition(site.stages.map(\.id) == ["ground", "shared"])
        var interior = stage
        interior["id"] = "interior"
        interior["file"] = "interior.glb"
        var exterior = stage
        exterior["id"] = "exterior"
        exterior["file"] = "exterior.glb"
        let reordered = try read(stages: [interior, stage, exterior, ground])
        precondition(reordered.openingStages.map(\.id) == ["ground", "exterior", "shared"])
        func context(_ id: String) -> [String: Any] {
            var entry = stage
            entry["id"] = id
            entry["file"] = id + ".glb"
            return entry
        }
        let world = try read(stages: [context("plants"), interior, context("surround"), stage,
                                      context("neighborhood"), exterior, context("rim"), ground])
        precondition(world.openingStages.map(\.id) == [
            "ground", "rim", "exterior", "shared", "neighborhood", "surround", "plants"
        ])
        reject("rim without ground", try read(stages: [context("rim"), stage]))
        reject("unknown context", try read(stages: [stage, context("unknown")]))
        let noSite = try read(stages: [interior, stage])
        precondition(noSite.openingStages.map(\.id) == ["shared"])
        reject("standalone terrain", try read(stages: [ground]))
        reject("duplicate ground", try read(stages: [ground, ground, stage]))
        let model = try read()
        precondition(model.floors == nil)
        let top = ["id": "roof", "label": "Roof"]
        let views: [[String: Any]] = [top, ["id": "entry", "label": "Entry", "cutY": 1.4]]
        let roomView: [String: Any] = ["id": "door", "label": "Door", "floor": "entry",
                                      "eye": [2, 1, 3], "target": [0, 1, 0]]
        let located = try read(floors: views, locations: [roomView])
        precondition(located.locations?.first?.eye == [2, 1, 3])
        precondition(located.locations?.first?.navigation == nil)
        for tag in ["look", "orbit"] {
            var tagged = roomView
            tagged["navigation"] = tag
            let result = try read(floors: views, locations: [tagged])
            precondition(result.locations?.first?.navigation?.rawValue == tag)
        }
        reject("missing camera floor", try read(locations: [roomView]))
        reject("duplicate camera", try read(floors: views, locations: [roomView, roomView]))
        for bad in [["target": [2, 1, 3]], ["target": [2, 0, 3]], ["eye": [0]], ["verticalFOV": 180], ["navigation": "walk"],
                    ["label": " "]] as [[String: Any]] {
            reject("invalid camera", try read(floors: views, locations: [roomView.merging(bad) { _, new in new }]))
        }
        var trees = context("plants")
        trees["visibleOn"] = ["entry"]
        trees["objects"] = [["node": 0, "visibleOn": ["entry"]] as [String: Any]]
        let study = try read(stages: [stage, trees], floors: views)
        precondition(!study.stages[1].includes(study.floors?.first))
        precondition(study.stages[1].includes(study.floors?.last))
        precondition(study.stages[1].objects?.first?.id == nil)
        for bad in [[], ["unknown"], ["entry", "entry"]] as [[String]] {
            trees["visibleOn"] = bad
            reject("site membership", try read(stages: [stage, trees], floors: views))
            var plants = context("plants")
            plants["objects"] = [["node": 0, "visibleOn": bad] as [String: Any]]
            reject("site placement", try read(stages: [stage, plants], floors: views))
        }
        tagged = stage
        tagged["visibleOn"] = ["roof"]
        reject("building stage gate", try read(stages: [tagged], floors: views))
        tagged = stage
        tagged["objects"] = trees["objects"]
        reject("anonymous building part", try read(stages: [tagged], floors: views))
        let cabin = try read(floors: [top, ["id": "loft", "label": "Loft", "cutY": 6.988],
                                      ["id": "one", "label": "1", "cutY": 4.194],
                                      ["id": "ground", "label": "G", "cutY": 1.4]])
        precondition(cabin.floors?.map(\.label) == ["Roof", "Loft", "1", "G"])
        let other = try read(floors: [["id": "all", "label": "House"], ["id": "b", "label": "B", "cutY": -1]])
        precondition(other.floors?.map(\.label) == ["House", "B"])
        reject("duplicate floor", try read(floors: [top, ["id": "roof", "label": "L", "cutY": 2]]))
        reject("missing cut", try read(floors: [top, ["id": "a", "label": "A"]]))
        reject("no full model", try read(floors: [["id": "a", "label": "A", "cutY": 1]]))
        reject("version", try read(version: 2))
        reject("empty", try read(stages: []))
        reject("duplicate", try read(stages: [stage, stage]))
        reject("camera", try read(pose: Array(repeating: camera[3], count: 4)))
        var escape = stage
        escape["file"] = "../shared.glb"
        reject("path", try read(stages: [escape]))
        let file = root.appendingPathComponent("shared.glb")
        reject("missing", try model.stages[0].chunks(in: root))
        try Data([1, 2, 3]).write(to: file)
        reject("checksum", try model.stages[0].chunks(in: root))
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: root.appendingPathComponent("manifest.json"))
        reject("link", try Building.regularFile("shared.glb", in: root))
    }
}
