#if os(macOS) && DEBUG
import AppKit
import MetalSprockets
import SceneSprockets
import SceneSprocketsPBR

/// Draw the document through the same graph, camera and renderer as the viewer.
/// No window capture, desktop interaction or edits to the package are needed.
enum ReviewFrame {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard args.count == 4, ["--render-model", "--render-orbit"].contains(args[1]) else { return }
        Task { @MainActor in
            do {
                let building = try await BuildingLoader.load(URL(fileURLWithPath: args[2]))
                let scene = try await BuildingScene(building, environment: Daylight.environment.value)
                let size = CGSize(width: 2560, height: 1440)
                var camera = scene.initialCamera
                if args[1] == "--render-orbit" {
                    camera.drag(CGSize(width: -size.width / 3, height: size.height / 10), in: size)
                    camera.reframe(from: CGPoint(x: 1280, y: 720), to: CGPoint(x: 1200, y: 770),
                                   factor: 1.45, in: size)
                }
                let aspect = Float(size.width / size.height)
                let renderer = try OffscreenRenderer(size: size, colorUsage: Shadows.requiredColorUsage,
                                                     depthUsage: Shadows.requiredDepthUsage)
                let element = SceneGraphElement(sceneGraph: scene.graph, camera: scene.camera,
                    cameraMatrix: camera.matrix,
                    aspectRatio: aspect, renderers: [scene.renderer], cameraOverride: .orthographic(halfHeight: camera.halfHeight(in: size)),
                    shadows: scene.shadows, sampleCount: scene.sampleCount)
                let image = try renderer.render(element).cgImage
                let bitmap = NSBitmapImageRep(cgImage: image)
                guard let data = bitmap.representation(using: .png, properties: [:]) else {
                    throw PackageIssue("Could not encode the review image.")
                }
                try data.write(to: URL(fileURLWithPath: args[3]), options: .withoutOverwriting)
                exit(0)
            } catch { print(error); exit(1) }
        }
    }
}
#endif
