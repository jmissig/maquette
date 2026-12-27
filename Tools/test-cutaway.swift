import Foundation
import simd

@main
struct CutawayChecks {
    static func main() throws {
        let data = Data(#"""
        {"version":1,"levels":[{"floor":"a","baseY":0,"lowHeight":0.3,
          "rooms":[{"id":"low","baseY":-0.5,"outline":[[-4,-2],[0,-2],[0,2],[-4,2]]},
                   {"id":"high","outline":[[0,-2],[4,-2],[4,2],[0,2]]}],
          "walls":[{"id":"front","from":[-4,2],"to":[0,2],"left":"low","lower":["a"],"hide":["door"]},
                   {"id":"shared","from":[0,2],"to":[0,-2],"left":"low","right":"high","lower":["b"]}],
          "groups":[{"id":"top","rooms":["low"],"role":"overhead","parts":["lamp"]},
                    {"id":"keep","rooms":["low"],"role":"keep","parts":["desk"]}]}]}
        """#.utf8)
        let level = try JSONDecoder().decode(Cutaway.self, from: data).levels[0]
        func view(_ x: Float, _ z: Float, center: Float = -2, span: Float = 0.75, previous: Cutaway.Decision = .init()) -> Cutaway.Decision {
            var pose = matrix_identity_float4x4
            pose.columns.2 = SIMD4(x, 1, z, 0)
            pose.columns.3 = SIMD4(center + x * 10, 9.8, z * 10, 1)
            return level.decision(pose: pose, halfSpan: SIMD2(repeating: span), ceiling: 1.4, previous: previous)
        }
        let near = view(1, 1)
        // Same room and wall state; only the scenery changes as the eye turns.
        let tree = Cutaway.Blocker(min: [-2.2, 0, 2], max: [-1.8, 6, 3])
        let house = Cutaway.Blocker(min: [-3, 0, -5], max: [-1, 4, -2])
        func scenery(_ x: Float, _ z: Float, previous: Cutaway.Decision = .init()) -> Cutaway.Decision {
            var pose = matrix_identity_float4x4
            pose.columns.2 = SIMD4(x, 1, z, 0)
            pose.columns.3 = SIMD4(-2 + x * 10, 9.8, z * 10, 1)
            return level.decision(pose: pose, halfSpan: SIMD2(repeating: 0.75), ceiling: 1.4,
                                  previous: previous, blockers: ["tree": tree, "house": house])
        }
        let far = Cutaway.Blocker(min: [30, 0, 20], max: [32, 3, 25])
        let low = Cutaway.Blocker(min: [-2, -2, 0], max: [-1, -1, 1])
        let tall = Cutaway.Blocker(min: [30, 0, 20], max: [32, 25, 25])
        let candidates = level.candidates(["tree": tree, "house": house, "low": low, "far": far, "tall": tall])
        precondition(Set(candidates.keys) == ["tree", "house", "tall"])
        let front = scenery(0, 1)
        precondition(front.scenery == ["tree"] && front.loweredGroups.contains("tree"))
        precondition(scenery(0, -1, previous: front).scenery == ["house"])
        precondition(scenery(1, 1, previous: front).scenery.isEmpty)
        precondition(view(0, 1, previous: front).scenery.isEmpty)
        precondition(near.walls == ["front", "shared"] && near.hidden == ["lamp", "door"])
        precondition(near.lower["b"] == 0.3 && abs((near.lower["a"] ?? 0) + 0.2) < 0.001)
        precondition(view(-1, 1).walls == ["front"])
        precondition(view(1, -1).walls == ["shared"])
        precondition(view(-1, -1).hidden == ["lamp"] && view(-1, -1).walls.isEmpty)
        precondition(view(-0.01, 1, previous: near).walls == near.walls)
        let both = view(1, 1, center: 0, span: 5)
        precondition(both.rooms == ["low", "high"] && both.walls == ["front", "shared"])
        precondition(view(0, -1, center: 0, span: 5).walls == ["shared"])
        precondition(view(0, 1, center: -0.68, previous: both).rooms == both.rooms)
        precondition(view(0, 1, center: -0.68).rooms == ["low"])
        precondition(view(-1, 1, center: 2, previous: near).walls == ["shared"])
        precondition(view(1, 1, center: -6, previous: near) == .init())
        // A gap separates the target from the next room. Only the nearby
        // wall crosses sightlines to the visible portion of the target.
        let target = Cutaway.Room(id: "target", outline: [[-2,-2],[2,-2],[2,2],[-2,2]], baseY: nil)
        let other = Cutaway.Room(id: "other", outline: [[-2,2.2],[2,2.2],[2,6],[-2,6]], baseY: nil)
        func run(_ id: String, _ x: Float, _ z: Float) -> Cutaway.Wall {
            .init(id: id, from: [x,z], to: [x+4,z], left: nil, right: "other", lower: [id], hide: nil)
        }
        let separated = Cutaway.Level(floor: "b", baseY: 0, lowHeight: 0.3, rooms: [target,other],
            walls: [run("close",-2,2.2),run("far",-2,6),run("side",4,2.2),run("behind",-2,-3)], groups: nil)
        var camera = matrix_identity_float4x4
        camera.columns.2 = [0,0.5,0.866,0]
        camera.columns.3 = [0,5.3,8.66,1]
        let gap = separated.decision(pose: camera, halfSpan: [2,1], ceiling: 1.4, previous: .init())
        precondition(gap.rooms == ["target"] && gap.walls == ["close"])
        for path in CommandLine.arguments.dropFirst() {
            let model = try Building.read(from: URL(fileURLWithPath: path))
            print("Validated levels:", model.cutaway?.levels.count ?? 0)
        }
        print("Cutaway checks passed")
    }
}
