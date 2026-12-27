import Foundation
import simd

nonisolated struct Cutaway: Decodable {
    let version: Int
    let levels: [Level]

    struct Room: Decodable {
        let id: String
        let outline: [SIMD2<Float>]
        let baseY: Float?
    }

    struct Wall: Decodable {
        let id: String
        let from, to: SIMD2<Float>
        let left, right: String?
        let lower: [String]
        let hide: [String]?
    }

    struct Group: Decodable {
        enum Role: String, Decodable { case overhead, obstruction, keep }
        let id: String
        let role: Role
        let rooms, parts: [String]
    }

    struct Decision: Equatable {
        var floor: String?
        var rooms: Set<String> = []
        var walls: Set<String> = []
        var overheads: Set<String> = []
        var scenery: Set<String> = []
        var loweredGroups: Set<String> { walls.union(overheads).union(scenery) }
        var lower: [String: Float] = [:]
        var hidden: Set<String> = []
    }

    struct Blocker {
        var min, max: SIMD3<Float>
    }

    struct Level: Decodable {
        let floor: String
        let baseY, lowHeight: Float
        let rooms: [Room]
        let walls: [Wall]
        let groups: [Group]?

        // A 30° Iso ray can travel sqrt(3) metres horizontally per metre
        // above the room plane. Room AABBs overestimate reach at every yaw.
        func candidates(_ blockers: [String: Blocker]) -> [String: Blocker] {
            let targets = rooms.compactMap { room -> (SIMD2<Float>, SIMD2<Float>, Float)? in
                guard let start = room.outline.first else { return nil }
                return (room.outline.reduce(start, simd_min), room.outline.reduce(start, simd_max),
                        (room.baseY ?? baseY) + lowHeight)
            }
            return blockers.filter { _, box in
                let lo = SIMD2(box.min.x, box.min.z), hi = SIMD2(box.max.x, box.max.z)
                return targets.contains { minXZ, maxXZ, y in
                    let gap = simd_max(.zero, simd_max(minXZ - hi, lo - maxXZ))
                    let rise = box.max.y - y
                    return rise > 0 && length_squared(gap) <= 3.001 * rise * rise
                }
            }
        }

        // Clip a footprint against a half-plane in document XZ. Clipping a
        // concave room can leave zero-width bridges; signed area cancels them.
        private static func clip(_ polygon: [SIMD2<Float>], normal: SIMD2<Float>, limit: Float) -> [SIMD2<Float>] {
            guard var a = polygon.last else { return [] }
            var result: [SIMD2<Float>] = []
            var da = dot(a, normal) - limit
            for b in polygon {
                let db = dot(b, normal) - limit
                if (da > 0) != (db > 0) { result.append(a + (b - a) * (da / (da - db))) }
                if db <= 0 { result.append(b) }
                a = b
                da = db
            }
            return result
        }

        private static func area(_ polygon: [SIMD2<Float>]) -> Float {
            guard let origin = polygon.first, var a = polygon.last else { return 0 }
            var sum: Float = 0
            for b in polygon {
                sum += (a.x - origin.x) * (b.y - origin.y) - (a.y - origin.y) * (b.x - origin.x)
                a = b
            }
            return abs(sum) * 0.5
        }

        func decision(pose: simd_float4x4, halfSpan: SIMD2<Float>, ceiling: Float, previous: Decision,
                      blockers: [String: Blocker] = [:]) -> Decision {
            let eye = pose.columns.3
            let back = pose.columns.2
            let toward = SIMD2(back.x, back.z)
            guard back.y > 0.01, length_squared(toward) > 0.001 else { return Decision() }
            let direction = normalize(toward)
            let right = SIMD2(direction.y, -direction.x)
            let last = previous.floor == floor ? previous : Decision()
            var visible: [(id: String, y: Float, polygon: [SIMD2<Float>])] = []
            var result = Decision(floor: floor)
            for room in rooms {
                let y = (room.baseY ?? baseY) + lowHeight
                let center = SIMD2(eye.x, eye.z) - toward * ((eye.y - y) / back.y)
                let retained = last.rooms.contains(room.id)
                // Acquire inside the frame; release at the screen edge plus
                // a small world-space buffer, even on a tightly zoomed view.
                let inset = halfSpan * Float(0.82)
                let span = retained ? halfSpan + 0.12 : inset
                var polygon = room.outline
                for axis in [right, -right] {
                    polygon = Self.clip(polygon, normal: axis, limit: dot(center, axis) + span.x)
                }
                // Orthographic foreshortening along the camera's plan direction.
                for axis in [direction, -direction] {
                    polygon = Self.clip(polygon, normal: axis, limit: dot(center, axis) + span.y / back.y)
                }
                let threshold = min(1, Self.area(room.outline) * 0.25, inset.x * inset.y)
                guard Self.area(polygon) > threshold * (retained ? 0.55 : 1) else { continue }
                visible.append((room.id, y, polygon))
                result.rooms.insert(room.id)
            }
            guard !visible.isEmpty else { return Decision() }
            // Project only the portion above the target plane, away from the
            // eye. The swept XZ rectangle has edge normals X, Z and right.
            for (id, box) in blockers {
                let lo = SIMD2(box.min.x, box.min.z), hi = SIMD2(box.max.x, box.max.z)
                let mid = (lo + hi) / 2, radius = dot(abs(right), (hi - lo) / 2)
                guard abs(dot(mid - SIMD2(eye.x, eye.z), right)) <= halfSpan.x + radius + 0.12 else { continue }
                for target in visible where box.max.y > target.y {
                    let a = toward * (max(0, box.min.y - target.y) / back.y)
                    let b = toward * ((box.max.y - target.y) / back.y)
                    let lower = lo - simd_max(a, b), upper = hi - simd_min(a, b)
                    var polygon = Self.clip(target.polygon, normal: right, limit: dot(mid, right) + radius)
                    polygon = Self.clip(polygon, normal: -right, limit: -dot(mid, right) + radius)
                    polygon = Self.clip(polygon, normal: [1, 0], limit: upper.x)
                    polygon = Self.clip(polygon, normal: [-1, 0], limit: -lower.x)
                    polygon = Self.clip(polygon, normal: [0, 1], limit: upper.y)
                    polygon = Self.clip(polygon, normal: [0, -1], limit: -lower.y)
                    let threshold = min(0.12, halfSpan.x * halfSpan.y * 0.1)
                    if Self.area(polygon) > threshold * (last.scenery.contains(id) ? 0.5 : 1) {
                        result.scenery.insert(id)
                        break
                    }
                }
            }
            for wall in walls {
                let edge = normalize(wall.to - wall.from)
                let normal = SIMD2(-edge.y, edge.x)
                let facing = dot(direction, normal)
                let wasLow = last.walls.contains(wall.id)
                let left = wall.left.map(result.rooms.contains) ?? false
                let rightRoom = wall.right.map(result.rooms.contains) ?? false
                // Both rooms visible: a shared partition stays low across
                // edge-on turns instead of briefly popping up between them.
                if left || rightRoom {
                    let bias: Float = wasLow ? -0.035 : 0.035
                    if left && rightRoom || (left ? facing : -facing) > bias { result.walls.insert(wall.id) }
                    continue
                }

                // Another room's wall may cross the view. Sweep its finite
                // segment away from the camera, only as far as its section
                // height can obscure the visible floor. Keep distant walls.
                guard abs(facing) > 0.02 else { continue }
                let front = facing > 0 ? normal : -normal
                let x0 = dot(wall.from, right), x1 = dot(wall.to, right)
                let bound = dot(wall.from, front)
                for target in visible {
                    let depth = (ceiling - target.y) * abs(dot(toward, front)) / back.y
                    var overlap = Self.clip(target.polygon, normal: right, limit: max(x0, x1))
                    overlap = Self.clip(overlap, normal: -right, limit: -min(x0, x1))
                    overlap = Self.clip(overlap, normal: front, limit: bound)
                    overlap = Self.clip(overlap, normal: -front, limit: depth - bound)
                    if Self.area(overlap) > (wasLow ? 0.12 : 0.24) {
                        result.walls.insert(wall.id)
                        break
                    }
                }
            }
            // Avoid resolving thousands of part IDs on every gesture sample.
            if result.rooms == last.rooms && result.walls == last.walls && result.scenery == last.scenery { return last }
            for group in groups ?? [] where group.role == .overhead && !result.rooms.isDisjoint(with: group.rooms) {
                result.overheads.insert(group.id)
                result.hidden.formUnion(group.parts)
            }
            for wall in walls where result.walls.contains(wall.id) {
                let y = height(for: wall)
                for part in wall.lower { result.lower[part] = y }
                result.hidden.formUnion(wall.hide ?? [])
            }
            return result
        }
    }

    func validate(in building: Building) throws {
        let objects = building.stages.filter(\.isBuilding).flatMap { $0.objects ?? [] }
        var parts: [String: Building.Object] = [:]
        for part in objects {
            if let id = part.id { parts[id] = part }
        }
        let error = PackageIssue("Invalid cutaway metadata.")
        guard version == 1, !levels.isEmpty, Set(levels.map(\.floor)).count == levels.count else { throw error }
        for level in levels {
            guard let ceiling = building.floors?.first(where: { $0.id == level.floor })?.cutY,
                  level.lowHeight > 0, level.baseY + level.lowHeight < ceiling,
                  !level.rooms.isEmpty, !level.walls.isEmpty else { throw error }
            var rooms = Set<String>()
            for room in level.rooms {
                guard !room.id.isEmpty, rooms.insert(room.id).inserted,
                      (room.baseY ?? level.baseY) + level.lowHeight < ceiling,
                      room.outline.count >= 3, Set(room.outline).count == room.outline.count else { throw error }
                var area: Float = 0
                for (a, b) in zip(room.outline, room.outline.dropFirst() + room.outline.prefix(1)) {
                    area += a.x * b.y - b.x * a.y
                }
                guard area.isFinite, abs(area) > 0 else { throw error }
            }
            var used = Set<String>()
            var ids = Set<String>()
            func bind(_ references: [String]) throws {
                guard !references.isEmpty else { throw error }
                for id in references {
                    guard let part = parts[id], used.insert(id).inserted,
                          part.visibleOn?.contains(level.floor) != false else { throw error }
                }
            }
            for wall in level.walls {
                guard !wall.id.isEmpty, !wall.id.hasPrefix("iso-site:"), ids.insert(wall.id).inserted, wall.from != wall.to,
                      wall.left != wall.right, [wall.left, wall.right].compactMap({ $0 }).allSatisfy(rooms.contains)
                else { throw error }
                try bind(wall.lower)
                if let hide = wall.hide { try bind(hide) }
            }
            for group in level.groups ?? [] {
                guard !group.id.isEmpty, !group.id.hasPrefix("iso-site:"), ids.insert(group.id).inserted, !group.rooms.isEmpty,
                      rooms.isSuperset(of: group.rooms), Set(group.rooms).count == group.rooms.count else { throw error }
                try bind(group.parts)
            }
        }
    }
}

extension Cutaway {
    /// Progress is continuous across reversals. A full disappearance takes
    /// 120 ms; restoring the wall takes 250 ms. Never restart from an endpoint.
    nonisolated struct Fade {
        var opacity: Float
        var target: Float
        mutating func advance(seconds: Float) {
            let dt = max(0, seconds)
            if target < opacity {
                opacity = max(target, opacity - dt / 0.12)
            } else {
                opacity = min(target, opacity + dt / 0.25)
            }
        }
    }

    nonisolated struct Binding {
        let group: String
        let low: Float?
    }
}

extension Cutaway.Level {
    nonisolated func height(for wall: Cutaway.Wall) -> Float {
        let sides = rooms.filter { $0.id == wall.left || $0.id == wall.right }
        return (sides.map { $0.baseY ?? baseY }.max() ?? baseY) + lowHeight
    }

    // The package validator guarantees a single owner for each part.
    var bindings: [String: Cutaway.Binding] {
        var result: [String: Cutaway.Binding] = [:]
        for wall in walls {
            let y = height(for: wall)
            for id in wall.lower { result[id] = .init(group: wall.id, low: y) }
            for id in wall.hide ?? [] { result[id] = .init(group: wall.id, low: nil) }
        }
        for group in groups ?? [] where group.role == .overhead {
            for id in group.parts { result[id] = .init(group: group.id, low: nil) }
        }
        return result
    }
}
