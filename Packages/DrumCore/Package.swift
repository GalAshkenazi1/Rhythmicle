// swift-tools-version: 6.0
import PackageDescription

// Code that runs on the audio thread must not allocate memory. Unoptimised Swift does, even for ordinary generic code, so
// debug builds are optimised too, the app's included.
let realTime: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]

// Classes used on the audio thread also have to do without run-time exclusivity checks, which allocate at their first use
// on each thread. The checks at compile time stay. To run the tests once with the run-time checks on (then
// renderDoesNotAllocate fails, and only that):
//     ./scripts/test-core.sh -Xswiftc -enforce-exclusivity=checked --scratch-path /tmp/exclusivity
let audioThreadClasses: [SwiftSetting] = [.unsafeFlags(["-enforce-exclusivity=unchecked"])]

let package = Package(
    name: "DrumCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "DrumCore", targets: ["DrumCore"]),
        .library(name: "DrumAudio", targets: ["DrumAudio"]),
    ],
    targets: [
        .target(name: "DrumCore", resources: [.process("Presets/Resources")], swiftSettings: realTime),
        .target(name: "DrumAudio", dependencies: ["DrumCore"], swiftSettings: realTime + audioThreadClasses),
        .testTarget(name: "DrumCoreTests", dependencies: ["DrumCore"]),
        .testTarget(name: "DrumAudioTests", dependencies: ["DrumAudio", "DrumCore"]),
    ]
)
