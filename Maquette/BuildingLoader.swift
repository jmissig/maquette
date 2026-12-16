import Foundation
import Metal
import MetalSprocketsGLTF
import SwiftGLTF

nonisolated struct BuildingLoader {
    let opening: Building.Opening
    let assets: [(isGround: Bool, asset: GLTFAsset)]

    @concurrent static func load(_ url: URL) async throws -> Self {
        guard url.isFileURL, url.pathExtension.lowercased() == "maquette" else {
            throw PackageIssue("Choose a .maquette document.")
        }
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsFamily(.metal4) else {
            throw PackageIssue("This viewer requires a Metal 4 device.")
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var failure: NSError?
        var result: Result<Self, Error>?
        // The synchronous call borrows the stack error slot only until it returns.
        unsafe NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { folder in
            result = Result {
                try Task.checkCancellation()
                let building = try Building.read(from: folder)
                var assets: [(isGround: Bool, asset: GLTFAsset)] = []
                for stage in building.stages where stage.id != "interior" {
                    try Task.checkCancellation()
                    let asset = try autoreleasepool {
                        let chunks = try stage.chunks(in: folder)
                        let document = try JSONDecoder().decode(SwiftGLTF.Document.self, from: chunks.json)
                        let container = SwiftGLTF.Container(document: document, binaryBuffer: chunks.binary)
                        return try GLTFAsset(container: container, device: device)
                    }
                    guard !asset.opaqueInstances.isEmpty || !asset.blendedInstances.isEmpty else {
                        throw PackageIssue("No drawable geometry in \(stage.file).")
                    }
                    assets.append((stage.id == "ground", asset))
                }
                return Self(opening: building.opening, assets: assets)
            }
        }
        if let failure { throw failure }
        guard let result else { throw PackageIssue("Could not read the package. Check its download status.") }
        return try result.get()
    }
}
