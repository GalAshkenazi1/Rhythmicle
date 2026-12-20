import DrumAudio
import DrumCore
import Foundation
import Testing
@testable import DrumCircle

/// Kits and settings.
@MainActor @Suite struct LibraryTests {
    private let temp = TempLibrary()

    // MARK: Settings

    @Test func settingsAreKept() throws {
        let model = try temp.launch()
        #expect(model.settings == AppSettings())
        model.settings.latencyOffsetMs = -12
        model.settings.mixWithOthers = true
        #expect(temp.engine.mixWithOthers, "At once")
        #expect(abs(model.latencyModel.total + 0.012) < 1e-9)
        #expect(try temp.launch().settings == model.settings)
    }

    @Test func mixWithOthersIsAppliedAtLaunch() throws {
        temp.defaults.set(Data(#"{"mixWithOthers": true, "latencyOffsetMs": 20}"#.utf8), forKey: AppSettings.key)
        let model = try temp.launch()
        #expect(temp.engine.mixWithOthers)
        #expect(abs(model.latencyModel.total - 0.02) < 1e-9)
    }

    /// Another version of the app may know other settings. One that says nothing sensible must not reset the rest.
    @Test(arguments: [
        (#"{"mixWithOthers": true}"#, 0, true), (#"{"latencyOffsetMs": 15}"#, 15, false), ("{}", 0, false),
        (#"{"latencyOffsetMs": "loud", "mixWithOthers": true}"#, 0, true),
        (#"{"latencyOffsetMs": 7.5, "mixWithOthers": null, "keyPads": {"d": "clap"}}"#, 7.5, false),
        (#"{"latencyOffsetMs": 900, "mixWithOthers": true}"#, 50, true), ("not JSON", 0, false),
    ])
    func settingsFromAnotherVersion(json: String, offset: Double, mix: Bool) {
        temp.defaults.set(Data(json.utf8), forKey: AppSettings.key)
        let settings = AppSettings.load(from: temp.defaults)
        #expect(settings.latencyOffsetMs == offset && settings.mixWithOthers == mix)
    }

    // MARK: Kits

    @Test func importedKitsFollowTheSynth() async throws {
        let model = try temp.launch(), folder = try temp.sounds(["Kick 1.wav", "Snare 1.wav", "Loop 3.wav"])
        #expect(model.kits == [KitInfo(id: Song.builtInKitID, name: "Synth")])
        let before = try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()
        await model.importKit(from: folder)
        let report = try #require(model.importReport)
        #expect(report.matched == [.kick: "Kick 1.wav", .snare: "Snare 1.wav"] && report.unmatched == ["Loop 3.wav"])
        #expect(model.kits.map(\.name) == ["Synth", "Acoustic"] && model.notice == nil)
        #expect(model.song.kitID == Song.builtInKitID, "The song keeps its kit until the user chooses")
        #expect(try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted() == before)
        #expect(try temp.launch().kits == model.kits)
    }

    @Test func aFailedImportSaysWhy() async throws {
        let model = try temp.launch()
        await model.importKit(from: try temp.sounds(["Kick loop.wav"], in: "Beats"))
        #expect(model.importReport == nil && model.kits.count == 1 && !model.library.isImporting)
        #expect(model.notice?.text == KitImportError.onlyLoops("Beats").errorDescription)
    }

    @Test func aKitFillsItsGapsWithTheSynth() async throws {
        let model = try temp.launch()
        await model.importKit(from: try temp.sounds(["Kick 1.wav"]))
        let kit = model.library.kitSource(id: "acoustic")(44_100), synth = model.library.kitSource(id: "synth")(44_100)
        #expect(kit.sampleRate == 44_100)
        #expect(kit.sample(for: .kick)?.frames != synth.sample(for: .kick)?.frames)
        #expect(VoiceRole.allCases.allSatisfy { kit.sample(for: $0) != nil })
        #expect(kit.sample(for: .snare)?.frames == synth.sample(for: .snare)?.frames)
        let gone = model.library.kitSource(id: "gone")(44_100)
        #expect(gone.sample(for: .kick)?.frames == synth.sample(for: .kick)?.frames)
    }

    @Test func editsDoNotReloadTheKit() async throws {
        let model = try temp.launch()
        await model.importKit(from: try temp.sounds(["Kick 1.wav"]))
        #expect(temp.engine.kitCount == 0, "The engine starts with the Synth kit")
        model.setBPM(133)
        model.play()
        model.setKit("acoustic")
        #expect(temp.engine.kitCount == 1 && model.isPlaying)
        #expect(model.kitName == "Acoustic")
        model.setBPM(134)
        model.setKit("acoustic")
        model.saveNow()
        model.saveAs(name: "Second")
        #expect(temp.engine.kitCount == 1)

        model.open(preset: model.library.presets[0])
        #expect(temp.engine.kitCount == 2 && model.kitName == "Synth", "Each song brings its kit")
        model.open(preset: model.library.presets[1])
        #expect(temp.engine.kitCount == 2)
    }

    @Test func theLastSongsKitIsLoadedAtLaunch() throws {
        var song = Song.blank(name: "Mine")
        song.setKitID("gone")
        let model = try temp.launch(song: song)
        #expect(temp.engine.kitCount == 1)
        #expect(model.kitName == "Synth, because the song's kit is missing")
    }
}
