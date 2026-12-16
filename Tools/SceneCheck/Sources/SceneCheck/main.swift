import Foundation
import Metal
import MetalSprocketsGLTF
import SceneSprocketsPBR

enum Failure: Error { case missingStageOrGPU, emptyScene }
guard CommandLine.arguments.count > 1, let device = MTLCreateSystemDefaultDevice() else {
    throw Failure.missingStageOrGPU
}
for path in CommandLine.arguments.dropFirst() {
    try autoreleasepool {
        let url = URL(fileURLWithPath: path)
        let asset = try GLTFAsset(url: url, device: device)
        let result = try ModelFile.load(asset)
        let count = asset.opaqueInstances.count + asset.blendedInstances.count
        guard count > 0 else { throw Failure.emptyScene }
        print("\(url.lastPathComponent): \(count) instances, \(asset.materials.count) materials, \(asset.warnings.count) asset warnings, \(result.warnings.count) graph warnings")
        for warning in asset.warnings.prefix(5) { print(warning) }
        for warning in result.warnings.prefix(5) { print(warning) }
    }
}
