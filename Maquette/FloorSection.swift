import GeometryLite3D
import Metal
import MetalSupport
import SceneSprockets
import SwiftMesh
import simd

/// Horizontal sections of the static building only. Keep the original
/// content, not one copy of every cut per floor. Never hide a node's children.
final class FloorSection {
    private var originals: [(SceneGraph.Node, SceneGraph.Node.Content)] = []

    func apply(cutY: Float?, to house: SceneGraph.Node) {
        for (node, content) in originals { node.content = content }
        originals.removeAll(keepingCapacity: true)
        guard let cutY else { return }
        var stack = [house]
        while let node = stack.popLast() {
            guard node.isVisible else { continue }
            stack.append(contentsOf: node.children)
            guard case let .mesh(mesh, materials, casts, receives) = node.content,
                  let box = mesh.bounds else { continue }
            let m = node.worldTransform
            let normal = SIMD3(m.columns.0.y, m.columns.1.y, m.columns.2.y)
            let center = simd_dot(normal, (box.min + box.max) / 2) + m.columns.3.y
            let radius = simd_dot(simd_abs(normal), (box.max - box.min) / 2)
            guard center + radius > cutY else { continue }
            originals.append((node, node.content))
            if center - radius > cutY {
                node.content = .empty
            } else if let slice = mesh.section(normal: normal, limit: cutY - m.columns.3.y) {
                node.content = .mesh(slice, materials: materials, castsShadow: casts, receivesShadow: receives)
            } else {
                node.content = .empty
            }
        }
    }
}

extension MetalMesh {
    /// The loader expands the static PBR channels to tightly packed floats.
    /// Only crossing triangles need new vertices; interpolate all channels
    /// with the same edge fraction to keep UVs, normals and colors aligned.
    func section(normal: SIMD3<Float>, limit: Float, capped: Bool = false) -> MetalMesh? {
        guard vertexCount > 0, submeshes.allSatisfy({ $0.primitiveType == .triangle }) else { return self }
        var attributes = vertexAttributeData()
        guard let positions = attributes.first(where: { $0.semantic == .position }),
              positions.format == .float3,
              attributes.allSatisfy({ [.float2, .float3, .float4].contains($0.format) }) else { return self }
        func point(_ index: Int) -> SIMD3<Float> {
            let start = index * 12
            return SIMD3(positions.scalar(start), positions.scalar(start + 4), positions.scalar(start + 8))
        }
        let heights = (0..<vertexCount).map { simd_dot(normal, point($0)) - limit }
        var capVertices: [SectionCap.Vertex] = []
        var intersections: [(Int, Int, Float)] = []
        var parts: [SubmeshIndices] = []
        for submesh in submeshes {
            let input = submesh.indices
            var output: [UInt32] = []
            var polygon: [UInt32] = []
            var lines: [(Int, Int)] = []
            var boundary: [Int] = []
            for start in stride(from: 0, to: input.count - 2, by: 3) {
                polygon.removeAll(keepingCapacity: true)
                var previous = Int(input[start + 2])
                for k in start..<(start + 3) {
                    let current = Int(input[k])
                    let a = heights[previous], b = heights[current]
                    if (a < 0 && b > 0) || (a > 0 && b < 0) {
                        polygon.append(UInt32(vertexCount + intersections.count))
                        intersections.append((previous, current, a / (a - b)))
                    }
                    if b <= 0 { polygon.append(input[k]) }
                    previous = current
                }
                if capped && polygon.count >= 3 {
                    boundary.removeAll(keepingCapacity: true)
                    for index in polygon where index >= vertexCount || heights[Int(index)] == 0 {
                        boundary.append(Int(index))
                    }
                    if boundary.count == 2 { lines.append((boundary[0], boundary[1])) }
                }
                if polygon.count >= 3 {
                    output.append(contentsOf: polygon.prefix(3))
                    if polygon.count == 4 { output.append(contentsOf: [polygon[0], polygon[2], polygon[3]]) }
                }
            }
            if !lines.isEmpty, submeshes.count == 1 {
                var points = (0..<vertexCount).map(point)
                for (a,b,t) in intersections { points.append(points[a] + t * (points[b] - points[a])) }
                capVertices = SectionCap.triangles(points: points, segments: lines, normal: normal)
                let start = UInt32(points.count)
                output.append(contentsOf: start..<(start + UInt32(capVertices.count)))
            }
            parts.append(.init(label: submesh.label, indices: output))
        }
        guard parts.contains(where: { !$0.indices.isEmpty }) else { return nil }
        for index in attributes.indices {
            let source = attributes[index]
            let strideBytes = source.bytes.count / vertexCount
            var bytes = source.bytes
            for (a, b, t) in intersections {
                for component in stride(from: 0, to: strideBytes, by: 4) {
                    let x = source.scalar(a * strideBytes + component)
                    let y = source.scalar(b * strideBytes + component)
                    let bits = (x + t * (y - x)).bitPattern
                    for shift in [0, 8, 16, 24] { bytes.append(UInt8(truncatingIfNeeded: bits >> shift)) }
                }
            }
            var clipped = source
            clipped.bytes = bytes
            let up = simd_normalize(normal)
            for vertex in capVertices {
                for component in stride(from: 0, to: strideBytes, by: 4) {
                    let a = clipped.scalar(vertex.a * strideBytes + component)
                    let b = clipped.scalar(vertex.b * strideBytes + component)
                    let value = source.semantic == .normal && component < 12
                        ? up[component / 4] : a + vertex.fraction * (b - a)
                    for shift in [0, 8, 16, 24] { bytes.append(UInt8(truncatingIfNeeded: value.bitPattern >> shift)) }
                }
            }
            attributes[index].bytes = bytes
            attributes[index].count += intersections.count + capVertices.count
        }
        return MetalMesh(device: vertexBuffer.device, attributes: attributes, submeshes: parts, label: label)
    }
}

extension MetalMesh.VertexAttributeData {
    func scalar(_ i: Int) -> Float {
        let lo = UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8
        let hi = UInt32(bytes[i + 2]) | UInt32(bytes[i + 3]) << 8
        return Float(bitPattern: lo | hi << 16)
    }
}
