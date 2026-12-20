import simd

@main
struct WallMotionChecks {
    static func main() {
        var fade = Cutaway.Fade(opacity: 1, target: 0)
        fade.advance(seconds: 0.06)
        precondition(abs(fade.opacity - 0.5) < 0.0001)
        fade.target = 1
        fade.advance(seconds: 0.025)
        precondition(abs(fade.opacity - 0.6) < 0.0001)
        fade.target = 0
        fade.advance(seconds: 0.073)
        precondition(fade.opacity == 0)
        fade.target = 1
        fade.advance(seconds: 0.25)
        precondition(fade.opacity == 1)
        let points: [SIMD3<Float>] = [[0,0,0],[4,0,0],[4,0,4],[0,0,4],[1,0,1],[3,0,1],[3,0,3],[1,0,3]]
        let outer = [(0,1),(1,2),(2,3),(3,0)]
        let hole = [(4,5),(5,6),(6,7),(7,4)]
        func area(_ edges: [(Int,Int)]) -> Float {
            let vertices = SectionCap.triangles(points: points, segments: edges, normal: [0,1,0])
            let p = vertices.map { points[$0.a] + $0.fraction * (points[$0.b] - points[$0.a]) }
            var result: Float = 0
            for i in stride(from: 0, to: p.count, by: 3) {
                let normal = cross(p[i+1] - p[i], p[i+2] - p[i])
                precondition(normal.y >= 0)
                result += normal.y / 2
            }
            return result
        }
        precondition(area(outer) == 16 && area(outer + hole) == 12)
        precondition(area([(1,2)]) == 0)
        print("Fade reversal, endpoints, cap winding and holes passed")
    }
}
