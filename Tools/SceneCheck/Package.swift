// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SceneCheck",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/schwa/SceneSprockets", branch: "main"),
        .package(url: "https://github.com/schwa/MetalSprockets", branch: "main"),
    ],
    targets: [
        .executableTarget(name: "SceneCheck", dependencies: [
            .product(name: "MetalSprocketsGLTF", package: "SceneSprockets"),
            .product(name: "SceneSprocketsPBR", package: "SceneSprockets"),
            .product(name: "MetalSprockets", package: "MetalSprockets"),
        ]),
    ]
)
