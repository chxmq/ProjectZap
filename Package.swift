// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Zap",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Zap", targets: ["Zap"]),
    ],
    dependencies: [
        // The notch window, its shape and its expanded/compact/hidden states.
        .package(url: "https://github.com/MrKai77/DynamicNotchKit", exact: "1.1.0"),
        // The Kokoro voice, run on device through Core ML (Apache-2.0).
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.5"),
    ],
    targets: [
        .executableTarget(
            name: "Zap",
            dependencies: ["DynamicNotchKit", .product(name: "FluidAudio", package: "FluidAudio")],
            path: "Sources/Zap",
            exclude: ["Resources"],
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Vision"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Speech"),
            ]
        ),
        .testTarget(
            name: "ZapTests",
            dependencies: ["Zap", "DynamicNotchKit"],
            path: "Tests/ZapTests"
        ),
    ]
)
