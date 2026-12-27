import Foundation

nonisolated struct ViewerState: Codable, Equatable {
    let camera: OrbitCamera.Pose
    let floor: String?
    let lighting: String
    let time: Double
    let controlsHidden: Bool
    var locationID: String?
    var previousCamera: OrbitCamera.Pose?
}

/// The document is read-only. Store just a Files bookmark and a lightweight view.
nonisolated struct DocumentResume: Codable, Equatable {
    let bookmark: Data
    var view: ViewerState?
    var automatic: Bool

    @concurrent static func bookmark(for url: URL) async throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        return try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    @concurrent func resolve() async throws -> URL {
        try Task.checkCancellation()
        var stale = false
        // Every successful open creates a fresh bookmark, including stale ones.
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        guard url.isFileURL, url.pathExtension.lowercased() == "maquette" else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return url
    }

    // Only an opaque slot ID goes in SceneStorage. Keep the bookmark in the
    // protected app container, outside the document and outside backups.
    struct Store {
        let directory: URL
        let slot: UUID
        private var file: URL { directory.appendingPathComponent(slot.uuidString) }

        func read() throws -> DocumentResume? {
            do { return try JSONDecoder().decode(DocumentResume.self, from: Data(contentsOf: file)) }
            catch CocoaError.fileReadNoSuchFile { return nil }
        }

        func write(_ record: DocumentResume?) throws {
            guard let record else {
                do { try FileManager.default.removeItem(at: file) }
                catch CocoaError.fileNoSuchFile {}
                return
            }
            var folder = directory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            #if os(iOS)
            let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            #else
            let options: Data.WritingOptions = .atomic
            #endif
            try JSONEncoder().encode(record).write(to: file, options: options)
        }
    }
}
