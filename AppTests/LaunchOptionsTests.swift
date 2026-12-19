import Foundation
import Testing
@testable import DrumCircle

/// UI tests must never touch the user's songs or settings.
@Suite(.serialized) struct LaunchOptionsTests {
    @Test func theUserGetsHisOwnSongsAndSettings() {
        let options = LaunchOptions(arguments: ["app", "-AppleLanguages", "(en)"])
        #expect(options.songDirectory == .applicationSupportDirectory.appending(path: "Songs"))
        #expect(options.settings === UserDefaults.standard)
        #expect(options.song == nil)
    }

    @Test(arguments: ["-uitest", "-uitest-blank-song", "-uitest-full-song", "-uitest-keep", "-uitest-new"])
    func everyUITestGetsThrowawayOnes(argument: String) {
        let options = LaunchOptions(arguments: ["app", argument])
        #expect(options.songDirectory == LaunchOptions.temporarySongDirectory)
        #expect(options.settings !== UserDefaults.standard)
    }

    @Test func aUITestStartsWithNothingUnlessItAsks() throws {
        let file = LaunchOptions.temporarySongDirectory.appending(path: "song.json")
        let settings = LaunchOptions(arguments: ["-uitest"]).settings
        try FileManager.default.createDirectory(at: LaunchOptions.temporarySongDirectory, withIntermediateDirectories: true)
        try Data().write(to: file)
        settings.set(true, forKey: "test")

        let kept = LaunchOptions(arguments: ["-uitest", "-uitest-keep"])
        #expect(kept.settings.bool(forKey: "test") && FileManager.default.fileExists(atPath: file.path))
        let fresh = LaunchOptions(arguments: ["-uitest"])
        #expect(!fresh.settings.bool(forKey: "test") && !FileManager.default.fileExists(atPath: file.path))
    }
}
