#if os(macOS) && DEBUG
import AppKit
import MetalSprockets
import SceneSprockets
import SceneSprocketsPBR
import simd

/// Draw the document through the same graph, camera and renderer as the viewer.
/// No window capture, desktop interaction or edits to the package are needed.
enum ReviewFrame {
    static let size = CGSize(width: 2560, height: 1440)

    static func runIfRequested() {
        let args = CommandLine.arguments
        guard args.count == 4, ["--render-model", "--render-orbit", "--render-stages"].contains(args[1]) else { return }
        Task { @MainActor in
            do {
                let session = ModelSession(URL(fileURLWithPath: args[2]))
                let output = URL(fileURLWithPath: args[3])
                var preview: OrbitCamera?
                let start = ContinuousClock.now
                try await session.prepare { stage, scene in
                    print(stage.id, ContinuousClock.now - start, scene.graph.statistics.triangleCount,
                          "triangles,", FrameMeter.footprint() ?? 0, "bytes")
                    guard args[1] == "--render-stages" else { return }
                    if let preview {
                        guard simd_almost_equal_elements(preview.matrix, scene.framing.matrix, 0.0001),
                              preview.zoom == scene.framing.zoom else { throw PackageIssue("Camera moved during load.") }
                    } else {
                        move(&scene.framing)
                        preview = scene.framing
                        try render(scene, to: output.deletingPathExtension().appendingPathExtension("first.png"))
                    }
                }
                guard let scene = session.scene else { throw PackageIssue("No scene loaded.") }
                if args[1] == "--render-orbit" { move(&scene.framing) }
                try render(scene, to: output)
                exit(0)
            } catch { print(error); exit(1) }
        }
    }

    private static func move(_ camera: inout OrbitCamera) {
        camera.drag(CGSize(width: -size.width / 3, height: size.height / 10), in: size)
        camera.reframe(from: CGPoint(x: 1280, y: 720), to: CGPoint(x: 1200, y: 770),
                       factor: 1.45, in: size)
    }

    private static func render(_ scene: BuildingScene, to output: URL) throws {
        let renderer = try OffscreenRenderer(size: size, colorUsage: Shadows.requiredColorUsage,
                                             depthUsage: Shadows.requiredDepthUsage)
        let element = SceneGraphElement(sceneGraph: scene.graph, camera: scene.camera,
            cameraMatrix: scene.framing.matrix, aspectRatio: Float(size.width / size.height),
            renderers: [scene.renderer], cameraOverride: .orthographic(halfHeight: scene.framing.halfHeight(in: size)),
            shadows: scene.shadows, sampleCount: scene.sampleCount)
        let image = try renderer.render(element).cgImage
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw PackageIssue("Could not encode the review image.")
        }
        try data.write(to: output, options: .withoutOverwriting)
    }
}
#endif
