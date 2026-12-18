// swift-tools-version: 6.0
import PackageDescription

// For code that runs on the audio thread, where nothing may allocate memory:
// - Unoptimised Swift allocates for ordinary generic code, so debug builds are optimised too, the app's included.
// - Run-time exclusivity checks allocate at their first use on each thread. The checks at compile time stay.
let realTime: [SwiftSetting] = [
    .unsafeFlags(["-O"], .when(configuration: .debug)),
    .unsafeFlags(["-enforce-exclusivity=unchecked"]),
]

let package = Package(
    name: "DrumCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "DrumCore", targets: ["DrumCore"]),
        .library(name: "DrumAudio", targets: ["DrumAudio"]),
    ],
    targets: [
        .target(name: "DrumCore", resources: [.process("Presets/Resources")], swiftSettings: realTime),
        .target(name: "DrumAudio", dependencies: ["DrumCore"], swiftSettings: realTime),
        .testTarget(name: "DrumCoreTests", dependencies: ["DrumCore"]),
        .testTarget(name: "DrumAudioTests", dependencies: ["DrumAudio", "DrumCore"]),
    ]
)
