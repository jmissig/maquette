import SwiftGLTF

nonisolated extension SwiftGLTF.Document {
    var supportsResidentGeometry: Bool {
        // The direct path uses one visibility bit and one matrix per node.
        // Fall back for copies sharing an index or ambiguous parentage.
        guard !extensionsUsed.contains("EXT_mesh_gpu_instancing"),
              !nodes.contains(where: { $0.extensions?["EXT_mesh_gpu_instancing"] != nil }) else { return false }
        var children = Set<Int>()
        for node in nodes {
            for child in node.children where !children.insert(child.index).inserted { return false }
        }
        for scene in scenes {
            var roots = Set<Int>()
            for root in scene.nodes where children.contains(root.index) || !roots.insert(root.index).inserted {
                return false
            }
        }
        return animations.isEmpty && skins.isEmpty && cameras.isEmpty
            && !extensionsUsed.contains("KHR_lights_punctual")
            && !extensionsUsed.contains("KHR_materials_transmission")
            && extensions?["KHR_lights_punctual"] == nil
            && nodes.allSatisfy { $0.extensions?["KHR_lights_punctual"] == nil }
            && materials.allSatisfy { $0.alphaMode != .BLEND && $0.extensions?["KHR_materials_transmission"] == nil }
            && meshes.allSatisfy { $0.primitives.allSatisfy { $0.targets.isEmpty } }
    }

    /// SceneSprockets combines a glTF mesh's primitives, then its PBR builder
    /// packs the combined vertex array once per submesh. Keep static primitives
    /// separate until that path compacts the indices itself. No buffer edits.
    mutating func separateStaticPrimitives() {
        guard animations.isEmpty, skins.isEmpty,
              nodes.allSatisfy({ node in
                  node.children.allSatisfy { nodes.indices.contains($0.index) }
                      && (node.mesh.map { meshes.indices.contains($0.index) } ?? true)
              }),
              scenes.allSatisfy({ scene in scene.nodes.allSatisfy { nodes.indices.contains($0.index) } })
        else { return }

        // Don't rewrite a mesh shared with an instanced or weighted node.
        let excluded = Set(nodes.compactMap { node in
            node.extensions != nil || node.skin != nil || node.weights != nil ? node.mesh?.index : nil
        })
        var parts: [Int: [SwiftGLTF.Index<SwiftGLTF.Mesh>]] = [:]
        for index in meshes.indices where !excluded.contains(index) {
            let mesh = meshes[index]
            guard mesh.primitives.count > 1, mesh.weights.isEmpty, mesh.extensions == nil,
                  mesh.primitives.allSatisfy({ $0.targets.isEmpty }) else { continue }
            var ids = [SwiftGLTF.Index<SwiftGLTF.Mesh>(index)]
            for (offset, primitive) in mesh.primitives.enumerated() {
                let part = SwiftGLTF.Mesh(primitives: [primitive], name: mesh.name, extras: mesh.extras)
                if offset == 0 {
                    meshes[index] = part
                } else {
                    ids.append(.init(meshes.count))
                    meshes.append(part)
                }
            }
            parts[index] = ids
        }
        // Original indices, hierarchy and local transforms stay on the parent.
        for index in nodes.indices {
            let node = nodes[index]
            guard let mesh = node.mesh, let ids = parts[mesh.index] else { continue }
            var children: [SwiftGLTF.Index<SwiftGLTF.Node>] = []
            for id in ids {
                children.append(.init(nodes.count))
                nodes.append(.init(mesh: id))
            }
            nodes[index] = .init(name: node.name, children: children + node.children, camera: node.camera,
                                 matrix: node.matrix, translation: node.translation, rotation: node.rotation,
                                 scale: node.scale, extras: node.extras)
        }
    }
}
