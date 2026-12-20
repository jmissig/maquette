import Foundation
import simd

@main
struct ResumeChecks {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let package = root.appending(path: "Test.maquette", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "Windows")
        let first = DocumentResume.Store(directory: folder, slot: UUID())
        let second = DocumentResume.Store(directory: folder, slot: UUID())
        let empty = try first.read()
        precondition(empty == nil)
        let bookmark = try await DocumentResume.bookmark(for: package)
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = [12, 4, 30, 1]
        let initial = OrbitCamera(opening: matrix, width: 40, height: 20, buildingCenter: .zero)
        let size = CGSize(width: 480, height: 960)
        for mode in [CameraMode.iso, .elevation(.left), .perspective, .gyro] {
            var camera = initial
            let center = SIMD3<Float>(2, 1, 7)
            camera.refinePivot(center: center)
            camera.mode = mode
            camera.turnModel(clockwise: 0.7)
            camera.drag(.init(width: 17, height: 23), in: size)
            camera.orbit(yawBy: 1.1, tiltBy: 0.23)
            camera.magnify(2.5)
            let view = ViewerState(camera: camera.savedPose, floor: "first", lighting: "winter",
                                   time: 0.7, controlsHidden: true)
            let record = DocumentResume(bookmark: bookmark, view: view, automatic: true)
            try first.write(record)
            guard let stored = try first.read(), let saved = stored.view else { fatalError() }
            precondition(stored == record)
            let url = try await stored.resolve()
            precondition(url.resolvingSymlinksInPath().path == package.resolvingSymlinksInPath().path)
            var again = initial
            again.refinePivot(center: [100, -10, 60])
            again.restore(saved.camera)
            again.refinePivot(center: center)
            precondition(again.mode == (mode == .gyro ? .perspective : mode))
            precondition(again.zoom == camera.zoom)
            precondition(simd_almost_equal_elements(again.viewMatrix(in: size), camera.viewMatrix(in: size), 0.0001))
        }
        let other = try second.read()
        precondition(other == nil)
        let interrupted = DocumentResume(bookmark: bookmark, view: nil, automatic: false)
        try second.write(interrupted)
        try first.write(nil)
        let closed = try first.read()
        let retained = try second.read()
        precondition(closed == nil && retained == interrupted)
        try first.write(nil)
        do {
            _ = try await DocumentResume(bookmark: Data(), view: nil, automatic: false).resolve()
            fatalError("Accepted an invalid bookmark")
        } catch {}
        print("Camera modes, bookmarks, window isolation, explicit close and interrupted state passed.")
    }
}
