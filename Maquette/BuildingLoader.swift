import ImageIO
import Foundation
import Metal
import MetalSprocketsGLTF
import SwiftGLTF

nonisolated enum BuildingLoader {
    // Each read finishes inside its coordinator. Never hold the coordination lock
    // while preparing GPU resources or waiting on the main actor.
    private static func read<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
        try Task.checkCancellation()
        var failure: NSError?
        var result: Result<T, Error>?
        // The synchronous call borrows the stack error slot only until it returns.
        unsafe NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { folder in
            result = Result { try body(folder) }
        }
        if let failure { throw failure }
        guard let result else { throw PackageIssue("Could not read the document. Check its download status.") }
        return try result.get()
    }

    @concurrent static func availability(at url: URL) async -> LocalizedStringResource {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemIsDownloadingKey, .ubiquitousItemDownloadingStatusKey])
        if values?.ubiquitousItemIsDownloading == true { return "Downloading from iCloud…" }
        if let state = values?.ubiquitousItemDownloadingStatus, state != .current { return "Waiting for iCloud…" }
        return "Verifying model…"
    }

    @concurrent static func manifest(at url: URL, opening: Bool = false) async throws -> (model: Building, revision: Data) {
        guard url.isFileURL, url.pathExtension.lowercased() == "maquette" else {
            throw PackageIssue("Choose a .maquette document.")
        }
        guard MTLCreateSystemDefaultDevice()?.supportsFamily(.metal4) == true else {
            throw PackageIssue("This viewer requires a Metal 4 device.")
        }
        let data: (data: Data, revision: Data)
        #if os(iOS)
        if opening, let bytes = try await ModelDocument.openManifest(at: url) {
            data = bytes
        } else {
            // Some providers can service a coordinated read even when UIKit
            // can't establish a document session. Preserve that open path.
            data = try manifestBytes(at: url)
        }
        #else
        data = try manifestBytes(at: url)
        #endif
        return (try Building.decode(data.data), data.revision)
    }

    private static func manifestBytes(at url: URL) throws -> (data: Data, revision: Data) {
        try read(url) { try ModelArchive($0).model() }
    }

    // A preview is optional decoration. Check the original digest and downsample
    // before handing anything to the UI, even for a small compressed JPEG.
    @concurrent static func preview(_ digest: String, at url: URL) async -> CGImage? {
        guard let data = try? read(url, { try ModelArchive($0).bytes("preview.jpg", matching: digest) }),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.jpeg" else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    @concurrent static func skybox(_ manifest: Building, at url: URL) async throws -> Skybox? {
        guard let sky = manifest.skybox else { return nil }
        let data = try read(url) { try sky.bytes(in: $0) }
        try await GPUAccess.waitUntilActive()
        let north = manifest.solar?.north ?? sky.north ?? 0
        return try Skybox(data: data, offset: (north - sky.centerBearing) / 360)
    }

    @concurrent static func asset(_ stage: Building.Stage, at url: URL,
                                  progress: @escaping @Sendable (Double) -> Void) async throws -> GLTFAsset {
        guard let device = MTLCreateSystemDefaultDevice() else { throw PackageIssue("Metal unavailable.") }
        // Hash against the original manifest even if iCloud replaces a file between stages.
        let container = try autoreleasepool {
            let chunks = try read(url) { folder in
                try stage.chunks(in: folder) { progress($0 / 4) }
            }
            progress(0.5)
            try Task.checkCancellation()
            var document = try JSONDecoder().decode(SwiftGLTF.Document.self, from: chunks.json)
            if ResidentStage.order(for: stage.id) == nil || !document.supportsResidentGeometry {
                document.separateStaticPrimitives()
            }
            return SwiftGLTF.Container(document: document, binaryBuffer: chunks.binary)
        }
        progress(0.75)
        try await GPUAccess.waitUntilActive()
        return try autoreleasepool {
            let asset = try GLTFAsset(container: container, device: device)
            guard !asset.opaqueInstances.isEmpty || !asset.blendedInstances.isEmpty else {
                throw PackageIssue("No drawable geometry in \(stage.file).")
            }
            return asset
        }
    }
}

#if os(iOS)
import Synchronization
import UIKit

// Give UIKit the package URL for user opens, without materializing a potentially
// enormous FileWrapper. UIDocument coordinates read(from:) on its own queue.
private final class ModelDocument: UIDocument {
    private let manifest = Mutex<Result<(data: Data, revision: Data), Error>?>(nil)

    override nonisolated func read(from url: URL) throws {
        let result = Result { try ModelArchive(url).model() }
        manifest.withLock { $0 = result }
        _ = try result.get()
    }

    static func openManifest(at url: URL) async throws -> (data: Data, revision: Data)? {
        let document = ModelDocument(fileURL: url)
        let opened = await document.open()
        let result = document.manifest.withLock { $0 }
        if opened { _ = await document.close() }
        try Task.checkCancellation()
        return try result?.get()
    }
}
#endif
