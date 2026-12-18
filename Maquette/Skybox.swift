import Foundation
import GeometryLite3D
import ImageIO
import MetalKit
import MetalSprockets
import SceneSprockets
import simd

/// Background only: lighting and reflections stay independent of the photograph.
nonisolated struct Skybox {
    let texture: MTLTexture
    let offset: Float
    private let vertex: VertexShader
    private let fragment: FragmentShader

    init(data: Data, offset: Float) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              CGImageSourceGetCount(source) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              (1...4096).contains(height), width == 2 * height,
              info[kCGImagePropertyDepth] as? Int == 8,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let device = MTLCreateSystemDefaultDevice() else {
            throw PackageIssue("Expected a 2:1, 8-bit skybox PNG up to 8192 × 4096.")
        }
        texture = try MTKTextureLoader(device: device).newTexture(cgImage: image, options: [
            .SRGB: true, .origin: MTKTextureLoader.Origin.topLeft, .generateMipmaps: true
        ])
        self.offset = offset
        let library = try ShaderLibrary(bundle: .main, device: device)
        vertex = try library.maquetteSkyVertex
        fragment = try library.maquetteSkyFragment
    }

    func draw(_ context: RenderContext) -> AnyElement {
        let p = context.projectionMatrix
        // Orthographic rays are parallel. Give just their backdrop the same
        // 60° vertical field as Perspective, independent of pan and model scale.
        let y: Float = p.columns.3.w == 0 ? 1 / p.columns.1.y : 1 / sqrt(3)
        let x = y * p.columns.1.y / p.columns.0.x
        let basis = context.viewMatrix.transpose
        let rays = simd_float3x3(basis.columns.0.xyz * x, basis.columns.1.xyz * y, -basis.columns.2.xyz)
        return Background(sky: self, rays: rays).eraseToAnyElement()
    }

    private struct Background: Element {
        let sky: Skybox
        let rays: simd_float3x3

        var body: some Element {
            get throws {
                try RenderPipeline(label: "Panorama", vertexShader: sky.vertex, fragmentShader: sky.fragment) {
                    Draw { encoder in
                        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
                    }
                    .parameter("rays", value: rays)
                    .parameter("offset", value: sky.offset)
                    .parameter("panorama", texture: sky.texture)
                }
                .depthCompare(function: .always, writes: false)
            }
        }
    }
}
