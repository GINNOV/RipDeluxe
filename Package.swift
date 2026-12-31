// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RipDeluxeCore",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "RipDeluxeCore",
            targets: ["RipDeluxeCore"]
        )
    ],
    targets: [
        .target(
            name: "RipDeluxeCore",
            path: "Sources/RipDeluxeCore",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ImageIO"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "RipDeluxeCoreTests",
            dependencies: ["RipDeluxeCore"],
            path: "Tests/RipDeluxeCoreTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
