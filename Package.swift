// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Zap",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Zap", targets: ["Zap"]),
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
