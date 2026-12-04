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
        // Auto-update from a signed appcast (MIT).
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "Zap",
            dependencies: [
                "DynamicNotchKit",
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/Zap",
            exclude: ["Resources"],
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Vision"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Speech"),
                // Zap.app carries Sparkle.framework in Contents/Frameworks (scripts/build-app.sh).
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(
            name: "ZapTests",
            dependencies: ["Zap", "DynamicNotchKit"],
            path: "Tests/ZapTests"
        ),
    ]
)
