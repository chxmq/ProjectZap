// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Zap",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Zap", targets: ["Zap"]),
    ],
    dependencies: [
    ],
    targets: [
        .executableTarget(
            name: "Zap",
            dependencies: [],
            path: "Sources/Zap",
            exclude: ["Resources"],
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Vision"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("Speech"),
                .linkedFramework("VideoToolbox"),
            ]
        ),
        .testTarget(
            name: "ZapTests",
            dependencies: ["Zap"],
            path: "Tests/ZapTests"
        ),
    ]
)
