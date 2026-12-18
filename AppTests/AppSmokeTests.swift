import Foundation
import Testing

/// These tests run inside the app, so `Bundle.main` is DrumCircle itself.
@Test func appDeclaresBackgroundAudio() {
    let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
    #expect(modes == ["audio"])
}
