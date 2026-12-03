// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Zap",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Zap", targets: ["Zap"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.5"),
    ],
    targets: [
        .executableTarget(
            name: "Zap",
            dependencies: [.product(name: "FluidAudio", package: "FluidAudio")],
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
            dependencies: ["Zap"],
            path: "Tests/ZapTests"
        ),
    ]
)
