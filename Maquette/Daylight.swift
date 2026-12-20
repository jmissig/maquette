import Foundation
import MetalSprocketsLighting
import simd

/// Lighting for an open-air scale model, independent of site-specific sun positions.
@MainActor enum Daylight {
    // Filter the HDR panorama once. SceneSprockets uses the same sky for diffuse
    // irradiance and roughness-dependent reflections; no network or bundled HDRI.
    private static let cache = GPUResource<LightingEnvironment>()

    static func environment() async throws -> LightingEnvironment {
        try await cache.value {
            try await GPUAccess.prepare { try await build() }
        }
    }

    @concurrent private static func build() async throws -> LightingEnvironment {
        let width = 256, height = width / 2
        var pixels = [Float16]()
        pixels.reserveCapacity(width * height * 4)
        let skylight = simd_normalize(SIMD3<Float>(-0.65, 0.45, 0.6))
        for y in 0..<height {
            let latitude = Float.pi * (0.5 - (Float(y) + 0.5) / Float(height))
            let elevation = sin(latitude)
            let horizon = SIMD3<Float>(0.78, 0.82, 0.86)
            let zenith = SIMD3<Float>(0.39, 0.56, 0.82)
            let ground = SIMD3<Float>(0.27, 0.21, 0.15)
            let base = elevation >= 0
                ? horizon + (zenith - horizon) * elevation
                : ground + (horizon - ground) * exp(elevation * 14)
            for x in 0..<width {
                let azimuth = 2 * Float.pi * (Float(x) + 0.5) / Float(width)
                let ray = SIMD3(cos(latitude) * cos(azimuth), elevation, cos(latitude) * sin(azimuth))
                let glow = pow(max(0, simd_dot(ray, skylight)), 12)
                let light = base + SIMD3<Float>(2.6, 2.4, 2.1) * glow
                pixels.append(contentsOf: [Float16(light.x), Float16(light.y), Float16(light.z), 1])
            }
        }
        try await GPUAccess.waitUntilActive()
        return try LightingEnvironment(source: .equirectangularPixels(width: width, height: height, rgba: pixels))
    }
}
