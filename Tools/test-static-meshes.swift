import SwiftGLTF

@main struct StaticMeshTests {
    static func main() {
        let parts = [0, 1].map { SwiftGLTF.Mesh.Primitive(attributes: [.POSITION: .init($0)], material: .init($0)) }
        let mesh = SwiftGLTF.Mesh(primitives: parts, name: "Two finishes")
        let parent = SwiftGLTF.Node(name: "Wall", children: [.init(1)], mesh: .init(0), translation: [1, 2, 3])
        let instance = SwiftGLTF.Node(mesh: .init(0), scale: [2, 2, 2])
        let original = Document(nodes: [parent, instance], meshes: [mesh])
        var candidate = original
        candidate.materials = [.init(alphaMode: .MASK), .init(alphaMode: .OPAQUE)]
        precondition(candidate.supportsResidentGeometry)
        candidate.materials.append(.init(alphaMode: .BLEND))
        precondition(!candidate.supportsResidentGeometry)
        candidate = original
        candidate.extensionsUsed = ["KHR_materials_transmission"]
        precondition(!candidate.supportsResidentGeometry)
        candidate = original
        candidate.extensionsUsed = ["EXT_mesh_gpu_instancing"]
        precondition(!candidate.supportsResidentGeometry)
        candidate = Document(nodes: [parent, instance, parent], meshes: [mesh])
        precondition(!candidate.supportsResidentGeometry)
        candidate = Document(nodes: [.init(mesh: .init(0), extensions: .init(["EXT_mesh_gpu_instancing": .object([:])]))], meshes: [mesh])
        precondition(!candidate.supportsResidentGeometry)
        candidate = original
        candidate.extensions = .init(["KHR_lights_punctual": .object([:])])
        precondition(!candidate.supportsResidentGeometry)
        candidate = original
        candidate.materials = [.init(extensions: .init(["KHR_materials_transmission": .object([:])]))]
        precondition(!candidate.supportsResidentGeometry)
        var doc = original
        doc.separateStaticPrimitives()
        precondition(doc.meshes.map(\.primitives) == parts.map { [$0] })
        precondition(doc.nodes[0].translation == parent.translation && doc.nodes[1].scale == instance.scale)
        precondition(doc.nodes[0].children.map(\.index) == [2, 3, 1])
        precondition(doc.nodes[1].children.map(\.index) == [4, 5])
        precondition(doc.nodes.map { $0.mesh?.index } == [nil, nil, 0, 1, 0, 1])
        let split = doc
        doc.separateStaticPrimitives()
        precondition(doc == split)
        for special in [SwiftGLTF.Node(mesh: .init(0), skin: .init(0)),
                        .init(mesh: .init(0), weights: [1]),
                        .init(mesh: .init(0), extensions: .init(["EXT_mesh_gpu_instancing": .object([:])])),
                        .init(mesh: .init(1)),
                        .init(children: [.init(2)], mesh: .init(0))] {
            var untouched = Document(nodes: [parent, special], meshes: [mesh])
            let before = untouched
            untouched.separateStaticPrimitives()
            precondition(untouched == before)
        }
        print("Static mesh checks passed")
    }
}
