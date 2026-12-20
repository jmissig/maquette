import simd

/// Sweep a closed cross-section in its own plane. Pair crossings by parity
/// so separate islands, recesses and nested openings stay separate.
nonisolated enum SectionCap {
    struct Vertex {
        let a, b: Int
        let fraction: Float
    }

    static func triangles(points: [SIMD3<Float>], segments: [(Int, Int)], normal: SIMD3<Float>) -> [Vertex] {
        guard !segments.isEmpty, length_squared(normal) > 0 else { return [] }
        let n = normalize(normal)
        let u = normalize(cross(n, abs(n.x) < 0.8 ? SIMD3(1,0,0) : SIMD3(0,1,0)))
        let v = cross(n, u)
        let p = points.map { SIMD2(dot($0, u), dot($0, v)) }
        var xs = Set<Float>()
        var edges: [(Int, Int)] = []
        for (a,b) in segments where p[a].x != p[b].x {
            xs.insert(p[a].x)
            xs.insert(p[b].x)
            edges.append(p[a].x < p[b].x ? (a,b) : (b,a))
        }
        let stops = xs.sorted()
        var result: [Vertex] = []
        // Decline pathological or open input instead of inventing a bridge.
        guard edges.count <= 2048 else { return [] }
        for (x0, x1) in zip(stops, stops.dropFirst()) where x1 - x0 > 0.000001 {
            var lines: [(Float, Vertex, Vertex)] = []
            for (a,b) in edges where p[a].x <= x0 && p[b].x >= x1 {
                let d = p[b] - p[a]
                let t0 = (x0 - p[a].x) / d.x, t1 = (x1 - p[a].x) / d.x
                lines.append((p[a].y + d.y * ((t0 + t1) / 2),
                              Vertex(a: a, b: b, fraction: t0), Vertex(a: a, b: b, fraction: t1)))
            }
            guard lines.count.isMultiple(of: 2) else { return [] }
            lines.sort { $0.0 < $1.0 }
            for i in stride(from: 0, to: lines.count, by: 2) {
                let low = lines[i], high = lines[i+1]
                result.append(contentsOf: [low.1, low.2, high.2, low.1, high.2, high.1])
            }
        }
        return result
    }
}
