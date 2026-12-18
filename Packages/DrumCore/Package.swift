// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DrumCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "DrumCore", targets: ["DrumCore"]),
        .library(name: "DrumAudio", targets: ["DrumAudio"]),
    ],
    targets: [
        // Task 8 adds `resources: [.process("Presets/Resources")]` here, once that folder exists.
        .target(name: "DrumCore"),
        .target(name: "DrumAudio", dependencies: ["DrumCore"]),
        .testTarget(name: "DrumCoreTests", dependencies: ["DrumCore"]),
        .testTarget(name: "DrumAudioTests", dependencies: ["DrumAudio", "DrumCore"]),
    ]
)
