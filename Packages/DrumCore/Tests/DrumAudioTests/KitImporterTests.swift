import AVFoundation
import DrumCore
import Foundation
import Testing
@testable import DrumAudio

/// A folder to import from and an empty kits folder, removed when the test ends.
private final class Folders {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("kit-import-\(UUID().uuidString)")
    var source: URL { root.appendingPathComponent("source") }
    var kits: URL { root.appendingPathComponent("kits") }

    init() throws {
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    /// Makes the folders in `path` too.
    func url(_ path: String) throws -> URL {
        let url = source.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return url
    }

    func data(_ path: String, _ data: Data = Data()) throws { try data.write(to: url(path)) }

    /// A 24-bit file in the format its extension names, AAC for m4a. `signal` gets the channel and the frame.
    func audio(_ path: String, rate: Double = 48_000, channels: Int = 1, frames: Int = 4_800,
               floats: Bool = false, _ signal: (Int, Int) -> Float = { _, _ in 0.5 }) throws {
        var settings: [String: Any] = [AVSampleRateKey: rate, AVNumberOfChannelsKey: channels]
        if path.hasSuffix("m4a") {
            settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
        } else {
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = floats ? 32 : 24
            settings[AVLinearPCMIsFloatKey] = floats
            settings[AVLinearPCMIsBigEndianKey] = path.hasSuffix("aif")
        }
        let file = try AVAudioFile(forWriting: url(path), settings: settings)
        let count = AVAudioFrameCount(frames)
        guard count > 0 else { return }
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count))
        buffer.frameLength = count
        for channel in 0..<channels {
            for i in 0..<frames { buffer.floatChannelData![channel][i] = signal(channel, i) }
        }
        try file.write(from: buffer)
    }

    func run(name: String = "My kit", sampleRate: Double = 48_000) throws -> ImportReport {
        try KitImporter.importKit(from: source, name: name, into: kits, sampleRate: sampleRate)
    }

    /// Everything in the kits folder, hidden files too.
    func kitFolders() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: kits.path)) ?? []).sorted()
    }

    /// Path, contents and modification date of everything in the source folder.
    func snapshot() throws -> [String: [AnyHashable]] {
        var result: [String: [AnyHashable]] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: source.path) {
            let file = source.appendingPathComponent(path)
            let date = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
            result[path] = [date, try? Data(contentsOf: file)]
        }
        return result
    }
}

private func sine(_ frequency: Double, rate: Double, level: Double = 0.5) -> (Int, Int) -> Float {
    { _, i in Float(level * sin(2 * .pi * frequency * Double(i) / rate)) }
}

private func peak(_ frames: some Sequence<Float>) -> Float { frames.reduce(0) { max($0, abs($1)) } }

// MARK: - Roles

@Test(arguments: [
    ("Kick_01.wav", .kick), ("OH Open Hat.wav", .openHat), ("HH closed.aif", .closedHat), ("SD-Ghost.wav", .snare),
    ("Floor Tom.wav", .tomLow), ("Hi Tom 2.wav", .tomHigh), ("Cowbell.wav", .cowbell), ("Kick01.wav", .kick),
    ("snare2.wav", .snare), ("HH1.wav", .closedHat), ("bdrum.wav", nil), ("notes.txt", nil),
    // One for each remaining rule.
    ("OHH.wav", .openHat), ("Foot Hat.wav", .pedalHat), ("PHH 2.wav", .pedalHat), ("Side Stick.wav", .rim),
    ("CP 3.wav", .clap), ("Tom.wav", .tomMid), ("Ride Bell.wav", .ride), ("CYM_4.WAV", .crash), ("Claves.caf", .clave),
    ("shk.m4a", .shaker), ("Wood Block.mp3", .click), ("Kick", nil), ("Kick.flac", nil),
    // The shapes of names found in real sample packs.
    ("160_ACME_HAT_3_OP.wav", .openHat), ("160_ACME_HAT_3_PDL.wav", .pedalHat), ("160_ACME_HAT_3_CL.wav", .closedHat),
    ("ACME_HiHat_1_(L+R).wav", .closedHat), ("ACME_Claps_2.wav", .clap), ("Bassdrum 4.wav", .kick),
    ("Bass Drum 4.wav", .kick), ("Drum and Bass Snare.wav", .snare), ("ACME_OpenHat.wav", .openHat),
    ("ACME_ClosedHat.wav", .closedHat), ("ACME_Rimshot.wav", .rim), ("160_ACME_PERC_RIDE_2.wav", .ride),
    ("ACME - 160 Kick 2.wav", .kick), ("160_ACME_TOPS_NIGHT.wav", nil), ("Bass 1.wav", nil), ("OP 1.wav", nil),
    // The short names of drum machines.
    ("808 OH 1.wav", .openHat), ("CH 02.wav", .closedHat), ("HHO.wav", .openHat), ("HHC3.wav", .closedHat),
    ("LT 1.wav", .tomLow), ("MT_2.wav", .tomMid), ("HT3.wav", .tomHigh), ("CY 1.wav", .crash),
    ("Kick OH.wav", .kick), ("Snare CH 2.wav", .snare), ("OP-Z Snare HT.wav", .snare),
    // Joined names.
    ("HiHatOpen.wav", .openHat), ("OpenHiHat2.wav", .openHat), ("ClosedHiHat.wav", .closedHat),
    ("KickDrum.wav", .kick), ("SnareDrum.wav", .snare), ("LowTom.wav", .tomLow), ("FloorTom.wav", .tomLow),
    ("MidTom.wav", .tomMid), ("Sidestick.wav", .rim), ("Handclap.wav", .clap), ("Woodblock.wav", .click),
    ("openhihats 3.wav", .openHat), ("FLOORTOM.wav", .tomLow), ("bDrum.wav", nil), ("Drum n Bass Drum 1.wav", nil),
    // Loops are no use as one drum hit.
    ("KickLoop.wav", nil), ("hatloops 2.wav", nil),
    ("Kick Loop.wav", nil), ("loops_hat.wav", nil), ("Snare Break 2.wav", nil), ("Breaks01 Ride.wav", nil),
] as [(String, VoiceRole?)])
func roleTable(name: String, role: VoiceRole?) {
    #expect(KitImporter.role(forFilename: name) == role)
}

@Test func foldersGiveTheRoleWhenTheFilenameDoesNot() throws {
    let f = try Folders()
    try f.audio("KICKS/Punchy.wav")
    try f.audio("KICKS/Hat 1.wav")
    try f.audio("Snares/Dry/Tight/One.wav")
    try f.audio("PERC/Thing.wav")
    let report = try f.run()
    #expect(report.matched
        == [.kick: "KICKS/Punchy.wav", .closedHat: "KICKS/Hat 1.wav", .snare: "Snares/Dry/Tight/One.wav"])
    #expect(report.unmatched == ["PERC/Thing.wav"])
    #expect(report.warnings == [])
}

@Test(arguments: [
    ("Open Hats/Hat 01", .openHat), ("Closed Hats/Hat 02", .closedHat), ("Hats/Open 1", .openHat),
    ("Hats/Pedal 1", .pedalHat), ("Hats/Closed 1", .closedHat), ("Hats/OH 1", .openHat), ("Toms/Low 1", .tomLow),
    ("Toms/Mid 1", .tomMid), ("Toms/High 1", .tomHigh),
    // The nearest word counts, the filename first.
    ("Open Hats/Closed 3", .closedHat), ("Open Hats/Hat Closed 3", .closedHat), ("Open Hats/Closed/Hat 1", .closedHat),
    ("Hats/Open/Dry/01", .openHat), ("Low Toms/Acme/Tom 1", .tomLow), ("Open Hats/Thing", .openHat),
    // Words that say nothing about this drum, or nothing definite.
    ("Lo-Fi Drums/Tom 1", .tomMid), ("Open Air Kit/Hat 1", .closedHat), ("Open and Closed Hats/Hat 1", .closedHat),
    ("Low, Mid, High Toms/Tom 1", .tomMid), ("Open Hats/Ride 1", .ride), ("Low Toms/Hat 1", .closedHat),
    ("Open/Thing", nil),
    // "Lo-Fi" and "Hi-Fi" are not heights, and "op" before a number or Z is an instrument.
    ("LoFi_Tom_High", .tomHigh), ("LoFi_Tom_Mid", .tomMid), ("LoFi_Tom_Low", .tomLow), ("LoFi Toms/Tom 1", .tomMid),
    ("Lo-Fi Toms/Tom 1", .tomMid), ("HiFi Toms/Tom 1", .tomMid), ("Hi-Fi Tom 1", .tomMid),
    ("OP-1 Hats/Hat 1", .closedHat), ("OP-Z Hats/Hat 1", .closedHat), ("OP1 Hats/Hat 1", .closedHat),
    ("HAT_OP_2", .openHat), ("HAT_OP_1", .openHat), ("HAT_OP_10", .openHat), ("OP-1 Hat 2", .closedHat),
    ("OP-Z_Hat_2", .closedHat), ("Hat OP-Z", .closedHat),
    ("HAT_3_OP_1", .openHat), ("HAT_OP1", .openHat), ("HAT_OP-10", .openHat),
    // A folder of several drums says nothing by itself.
    ("Kicks & Snares/01", nil), ("Kicks & Snares/Snare 1", .snare), ("Kicks & Snares/Snares/01", .snare),
    ("Kicks/Kicks & Snares/01", .kick), ("Hats, Cymbals/01", nil), ("Rides, Cymbals/01", nil), ("Snare Claps/01", nil),
    ("Kicks & Hats/CH 1", .closedHat), ("Open Hats & Claps/Hat 1", .openHat), ("Rim Shots/01", .rim),
    ("Low Toms/01", .tomLow), ("Bass Drum/01", .kick), ("Ride Cymbals/01", .ride), ("Ride Bell/01", .ride),
    ("Crash Cymbals/01", .crash), ("Side Stick/01", .rim), ("Kick Drums/01", .kick),
    ("Rim Click/01", .rim), ("Rimclicks/01", .rim), ("Snare Rims/01", .rim), ("Hi-Hat Cymbals/01", .closedHat),
    ("Snares, Rims/01", nil), ("Rims & Clicks/01", nil), ("SNARE_RIM_1", .snare),
    // Two words are one drum only if the first is singular.
    ("Hats_Cymbals/01", nil), ("HiHats Cymbals/01", nil), ("Rides Cymbals/01", nil), ("Rides_Bells/01", nil),
    ("Snares_Rims/01", nil), ("SnaresRims/01", nil), ("Rims Clicks/01", nil), ("Hat Cymbals/01", .closedHat),
    ("Snare_Rims/01", .rim), ("Rims Clicks/Rim 1", .rim), ("Snares_Rims/Snare 1", .snare),
    // The "hi" of a hi-hat is not a high tom.
    ("Hi-Hats & Toms/Tom 1", .tomMid), ("Toms & Hi Hats/Tom 2", .tomMid), ("HiHats & Toms/Tom 1", .tomMid),
    ("High Hats & Toms/Tom 1", .tomMid), ("Kick Snare Hi-Hat Tom/Tom 3", .tomMid), ("Toms/Hi-Hats/Tom 1", .tomMid),
    ("Hi-Hats & Toms/Tom High 1", .tomHigh), ("Hi-Hats & Toms/Tom Low 1", .tomLow),
    ("Hi Toms & Hi Hats/Tom 1", .tomHigh),
    // After the hat, "op" is open, unless the machine's name is in brackets.
    ("HH-OP-1", .openHat), ("Hat-Op-1", .openHat), ("Hats (OP-1)/Hat 2", .closedHat), ("Hat 2 [OP1]", .closedHat),
    ("Vocals/Oh 1", nil), ("Vocal/Oh 1", nil), ("Vox/Oh 1", nil), ("Vocals/Female/Oh 1", nil),
    // In a folder of hats or toms, any word for the kind counts.
    ("Hats/Open (Dry)/Hat 1", .openHat), ("Hats/Open Long/01", .openHat), ("Hats/Acme Open/01", .openHat),
    ("Open Long/Hat 1", .closedHat),
    // Short names give way to folders, and count only on their own or beside a drum machine's name.
    ("Vox/Female Oh 1", nil), ("Snares/CH 1", .snare), ("Kick/OH", .kick), ("Vox_Ch_2", nil), ("Perc CH1", nil),
    ("Bass Ch 1", nil), ("Room OH", nil), ("OhYeah", nil), ("808/OH 1", .openHat), ("TR-808 CH 2", .closedHat),
    ("LinnDrum_HHO", .openHat), ("Drum OH 1", nil), ("Hat OH 1", .openHat), ("Hats/OH/01", .openHat),
    ("Hats/Room OH", .closedHat), ("OH CH", nil), ("OH/Thing", nil),
    // "Bass drum" and the style of music.
    ("Drums - Bass Drum 1", .kick), ("Drums_BassDrum_01", .kick), ("Drum & Bass Drums/Thing", nil),
    ("Drum and Bass Drum 1", nil),
    // Loops, and names that only sound like them.
    ("LoopMasters_Kick_01", .kick), ("BreakBeat_Kick_1", .kick), ("LoopMasters/Kicks/Punchy", .kick),
    ("LoopCloud/Kicks/Punchy", .kick), ("BreakBeats/Kicks/Punchy", .kick),
    ("Break Kit/Kick", .kick), ("Drums (no loops)/Kick", .kick), ("LOOPS/BREAK/Amen 1", nil),
    ("Loops/Kick loop 3", nil), ("Kick Loops/Punchy", nil),
] as [(String, VoiceRole?)])
func rolesInFolders(path: String, role: VoiceRole?) throws {
    let f = try Folders()
    try f.audio("\(path).wav")
    try f.audio("Clave.wav")
    var expected: [VoiceRole: String] = [.clave: "Clave.wav"]
    if let role { expected[role] = "\(path).wav" }
    let report = try f.run()
    #expect(report.matched == expected)
    #expect(report.unmatched == (role == nil ? ["\(path).wav"] : []))
}

@Test func aDrumMachineFolderGivesAllItsRoles() throws {
    let f = try Folders()
    let roles: [String: VoiceRole] = [
        "BD": .kick, "SD": .snare, "LT": .tomLow, "MT": .tomMid, "HT": .tomHigh, "RS": .rim, "CP": .clap, "CB": .cowbell,
        "CY": .crash, "OH": .openHat, "CH": .closedHat,
    ]
    for name in roles.keys { try f.audio("808/\(name).wav") }
    let report = try f.run()
    #expect(report.matched == Dictionary(uniqueKeysWithValues: roles.map { ($1, "808/\($0).wav") }))
}

@Test func longNamesDoNotTakeLong() {
    let time = ContinuousClock().measure {
        #expect(KitImporter.role(forFilename: String(repeating: "hihat", count: 22) + "x.wav") == nil)
        let hats = String(repeating: "hihathihathihathihat1", count: 11)
        #expect(KitImporter.role(forFilename: "\(hats).wav") == .closedHat)
    }
    #expect(time < .seconds(1))
}

@Test func theChosenFoldersNameSaysWhichHat() throws {
    let f = try Folders()
    try f.audio("Open Hats/Hat 1.wav")
    let folder = f.source.appendingPathComponent("Open Hats")
    let report = try KitImporter.importKit(from: folder, name: "K", into: f.kits, sampleRate: 48_000)
    #expect(report.matched == [.openHat: "Hat 1.wav"])
}

@Test(arguments: [
    ("Hi-Hats & Toms", "Tom 1", .tomMid), ("Hi-Hats & Toms", "Tom High 1", .tomHigh),
    ("Hi-Hats & Toms", "Tom Low 1", .tomLow), ("Toms & Hi Hats", "Tom 2", .tomMid), ("HiHats & Toms", "Tom 1", .tomMid),
    ("High Hats & Toms", "Tom 1", .tomMid), ("Kick Snare Hi-Hat Tom", "Tom 3", .tomMid),
] as [(String, String, VoiceRole)])
func theHiHatsInTheChosenFoldersNameAreNotHighToms(chosen: String, file: String, role: VoiceRole) throws {
    let f = try Folders()
    try f.audio("\(chosen)/\(file).wav")
    let folder = f.source.appendingPathComponent(chosen)
    let report = try KitImporter.importKit(from: folder, name: "K", into: f.kits, sampleRate: 48_000)
    #expect(report.matched == [role: "\(file).wav"])
}

@Test func shortNamesComeAfterFolders() throws {
    let f = try Folders()
    try f.audio("808/OH 1.wav")
    try f.audio("Open Hats/Thing.wav")
    try f.audio("808/CY 1.wav")
    let report = try f.run()
    #expect(report.matched == [.openHat: "Open Hats/Thing.wav", .crash: "808/CY 1.wav"])
    #expect(report.unmatched == ["808/OH 1.wav"])
}

@Test func filesFromLoopFoldersAreTheLastChoice() throws {
    let f = try Folders()
    try f.audio("Loops/Kick 1.wav")
    try f.audio("KICKS/Punchy.wav")
    let report = try f.run()
    #expect(report.matched == [.kick: "KICKS/Punchy.wav"])
    #expect(report.unmatched == ["Loops/Kick 1.wav"])
}

@Test func nothingButLoopsIsSaidInTheError() throws {
    let f = try Folders()
    try f.audio("Loops/Amen 1.wav")
    try f.audio("Kick loop.wav")
    let error = #expect(throws: KitImportError.onlyLoops("source")) { try f.run() }
    #expect(try #require(error?.errorDescription).contains("loops"))
    try f.audio("Vocal.wav")
    let mixed = #expect(throws: KitImportError.self) { try f.run() }
    #expect(try #require(mixed?.errorDescription).contains("2 files were left out as loops"))
}

@Test func aFilenameMatchBeatsAFolderMatch() throws {
    let f = try Folders()
    try f.audio("Click/Aardvark.wav")
    try f.audio("Click/Click 1.wav")
    let report = try f.run()
    #expect(report.matched == [.click: "Click/Click 1.wav"])
    #expect(report.unmatched == ["Click/Aardvark.wav"])
}

@Test func loopsHiddenFilesAndVeryDeepFoldersAreNotUsed() throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    try f.audio("LOOPS/Hats/Tight 1.wav")
    try f.audio("Snare loop.wav")
    try f.audio(".Snare.wav")
    try f.audio(".hidden/Ride.wav")
    try f.audio("1/2/3/4/Crash.wav")
    try f.audio("1/2/3/4/5/Clap.wav")
    try f.data("notes.txt")
    let report = try f.run()
    #expect(report.matched == [.kick: "Kick.wav", .crash: "1/2/3/4/Crash.wav"])
    #expect(report.unmatched == ["Snare loop.wav", "LOOPS/Hats/Tight 1.wav"])
}

@Test func theChosenFoldersNameCountsForRolesButNotForLoops() throws {
    let f = try Folders()
    try f.audio("Break Kicks/One.wav")
    let folder = f.source.appendingPathComponent("Break Kicks")
    let report = try KitImporter.importKit(from: folder, name: "K", into: f.kits, sampleRate: 48_000)
    #expect(report.matched == [.kick: "One.wav"])
}

// MARK: - Choosing

@Test func unmatchedFilesAreReported() throws {
    let f = try Folders()
    for name in ["kick 3.wav", "Vocal.wav", "Kick 10.wav", "Kick 2.wav"] { try f.audio(name) }
    let report = try f.run()
    // Finder's order: 2, 3, 10.
    #expect(report.matched == [.kick: "Kick 2.wav"])
    #expect(report.unmatched == ["kick 3.wav", "Kick 10.wav", "Vocal.wav"])
}

@Test func importWarnsOnSilentFile() throws {
    let f = try Folders()
    try f.audio("Kick 1.wav") { _, _ in 0.0009 }
    try f.audio("Kick 2.wav")
    try f.audio("Snare.wav") { _, _ in 0 }
    let report = try f.run()
    #expect(report.matched == [.kick: "Kick 2.wav"])
    #expect(report.kit.samples.keys.sorted { $0.slot < $1.slot } == [.kick])
    #expect(report.warnings == ["Kick 1.wav is silent, so it was skipped", "Snare.wav is silent, so it was skipped"])
}

@Test func badFilesAreSkippedWithAWarning() throws {
    let f = try Folders()
    try f.data("Kick 1.wav")
    try f.data("Kick 2.wav", Data("this is not audio".utf8))
    try f.audio("Kick 3.wav", frames: 0)
    try f.audio("Kick 4.wav", floats: true) { _, i in i == 7 ? .nan : 0.5 }
    try f.audio("Kick 5.wav")
    try f.audio("Rim 1.wav", floats: true) { _, i in i == 7 ? 1e12 : 0.5 }
    try f.audio("Clap 1.wav", floats: true) { _, _ in 1.6 }
    try f.audio("Snare 1.wav")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: f.url("Snare 1.wav").path)
    let report = try f.run()
    #expect(report.matched == [.kick: "Kick 5.wav", .clap: "Clap 1.wav"])
    #expect(report.warnings == [
        "Kick 1.wav could not be read, so it was skipped", "Kick 2.wav could not be read, so it was skipped",
        "Kick 3.wav is empty, so it was skipped", "Kick 4.wav is damaged, so it was skipped",
        "Snare 1.wav could not be read, so it was skipped", "Rim 1.wav is damaged, so it was skipped",
    ])
}

@Test func soundsLostByTheImportAreNotCalledSilent() throws {
    let f = try Folders()
    try f.audio("Kick.wav", channels: 2) { channel, _ in channel == 0 ? 0.5 : -0.5 }
    try f.audio("Snare.wav", rate: 8_000, frames: 100_000) { _, i in i < 90_000 ? 0 : 0.5 }
    try f.audio("Rim.wav", rate: 8_000, frames: 160_000) { _, i in i < 150_000 ? 0 : 0.5 }
    try f.audio("Clap.wav")
    #expect(try f.run().warnings == [
        "Kick.wav cancels itself out when its channels are mixed to mono, so it was skipped",
        "Snare.wav has no sound in its first 10 s, so it was skipped",
        "Rim.wav has no sound in its first 10 s, so it was skipped",
    ])
}

/// Hits after 6 s, and after the 10 s in which a sound has to start.
@Test(arguments: [6, 12])
func noiseBeforeALateSoundIsNotTakenForTheSound(seconds: Int) throws {
    let f = try Folders()
    // Noise 40 dB below the sound is too loud to be cut as silence.
    func noise(until hit: Int) -> (Int, Int) -> Float { { _, i in i < hit ? (i % 2 == 0 ? 0.005 : -0.005) : 0.5 } }
    try f.audio("Kick 1.wav", rate: 8_000, frames: 8_000 * 13, noise(until: 8_000 * seconds))
    try f.audio("Kick 2.wav")
    try f.audio("Snare.wav", rate: 8_000, frames: 8_000 * 4, noise(until: 8_000 * 3))
    let report = try f.run()
    #expect(report.matched == [.kick: "Kick 2.wav", .snare: "Snare.wav"])
    #expect(report.warnings == ["Kick 1.wav has a long stretch of faint noise before its sound, so it was skipped"])
}

@Test(arguments: ["wav", "aif", "caf"])
func filesThatAreCutOffAreUsedWithAWarning(type: String) throws {
    let f = try Folders()
    let name = "Kick.\(type)"
    try f.audio(name, frames: 48_000)
    let url = try f.url(name)
    let whole = try Data(contentsOf: url)
    try whole.prefix(whole.count / 2).write(to: url)
    let report = try f.run()
    #expect(report.warnings == ["\(name) is cut off, so the end of the sound may be missing"])
    let frames = try #require(report.kit.samples[.kick]).frames
    #expect((20_000..<25_000).contains(frames.count))
    #expect(frames.last == 0)
    #expect(abs(frames[frames.count - 300] - 0.5) < 0.0001)
}

@Test func soundsThatStopDeadFadeOutButOthersStayAsTheyAre() throws {
    let f = try Folders()
    try f.audio("Kick.wav", floats: true)
    let decay: (Int, Int) -> Float = { _, i in Float(0.9 * exp(-Double(i) / 400)) }
    try f.audio("Snare.wav", floats: true, decay)
    let report = try f.run()
    let kick = try #require(report.kit.samples[.kick]).frames
    #expect(kick.count == 4_800)
    #expect(kick.last == 0)
    #expect(kick.prefix(4_800 - 240).allSatisfy { $0 == 0.5 })
    #expect(report.kit.samples[.snare]?.frames == (0..<4_800).map { decay(0, $0) })
    #expect(report.warnings == [])
}

// MARK: - Saving

@Test func theSourceFolderIsNotChanged() throws {
    let f = try Folders()
    try f.audio("Kick.wav", rate: 44_100, channels: 2)
    try f.audio("Sub/Snare.wav") { _, _ in 0 }
    try f.data("Hat.wav")
    let before = try f.snapshot()
    _ = try f.run()
    #expect(try f.snapshot() == before)
}

@Test func importWithNothingUsableThrowsAndLeavesNothing() throws {
    let f = try Folders()
    try f.audio("Vocal.wav")
    try f.audio("Kick.wav") { _, _ in 0 }
    let error = #expect(throws: KitImportError.self) { try f.run() }
    let text = try #require(error?.errorDescription)
    #expect(text.contains("“source”"))
    #expect(text.contains("Kick.wav is silent"))
    #expect(f.kitFolders() == [])

    let missing = f.root.appendingPathComponent("missing")
    #expect(throws: KitImportError.folderUnreadable("missing")) {
        try KitImporter.importKit(from: missing, name: "K", into: f.kits, sampleRate: 48_000)
    }
}

@Test func aFailedSaveLeavesNothing() throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    try FileManager.default.createDirectory(at: f.kits, withIntermediateDirectories: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: f.kits.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.kits.path) }
    let error = #expect(throws: KitImportError.couldNotSave("My kit")) { try f.run() }
    #expect(error?.errorDescription == "The kit “My kit” could not be saved.")
    #expect(f.kitFolders() == [])
}

@Test func aFullDiskIsSaidInTheError() throws {
    let full = [
        CocoaError(.fileWriteOutOfSpace) as NSError, NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)),
        NSError(domain: NSCocoaErrorDomain, code: 640,
                userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))]),
        NSError(domain: NSCocoaErrorDomain, code: 512,
                userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EDQUOT))]),
    ]
    for error in full {
        #expect(KitImporter.saveError(error, name: "K", bytesNeeded: 1, bytesFree: 9) == .diskFull("K"), "\(error)")
    }
    // What AVAudioFile says when the disk is full gives no hint of it.
    let audio = NSError(domain: "com.apple.coreaudio.avfaudio", code: -40)
    #expect(KitImporter.saveError(audio, name: "K", bytesNeeded: 9, bytesFree: 1) == .diskFull("K"))
    #expect(KitImporter.saveError(audio, name: "K", bytesNeeded: 1, bytesFree: 9) == .couldNotSave("K"))
    #expect(KitImporter.saveError(audio, name: "K", bytesNeeded: 1, bytesFree: nil) == .couldNotSave("K"))
    #expect(KitImportError.diskFull("K").errorDescription?.contains("not enough free space") == true)
}

@Test func simultaneousImportsAllGetTheirOwnKit() async throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    let source = f.source, kits = f.kits
    let ids = try await withThrowingTaskGroup(of: String.self) { group in
        for _ in 0..<12 {
            group.addTask {
                try KitImporter.importKit(from: source, name: "Same", into: kits, sampleRate: 48_000).kit.id
            }
        }
        return try await group.reduce(into: []) { $0.append($1) }
    }
    #expect(Set(ids) == Set(["same"] + (2...12).map { "same-\($0)" }))
    #expect(Set(KitLoader.loadAll(from: kits, sampleRate: 48_000).map(\.id)) == Set(ids))
    #expect(Set(f.kitFolders()) == Set(ids))
}

@Test func linkedFoldersWorkLikeRealOnes() throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    let files = FileManager.default
    let sourceLink = f.root.appendingPathComponent("Open Hats"), kitsLink = f.root.appendingPathComponent("kits link")
    try f.audio("Thing.wav")
    try files.createDirectory(at: f.kits, withIntermediateDirectories: true)
    try files.createSymbolicLink(at: sourceLink, withDestinationURL: f.source)
    try files.createSymbolicLink(at: kitsLink, withDestinationURL: f.kits)
    let report = try KitImporter.importKit(from: sourceLink, name: "", into: kitsLink, sampleRate: 48_000)
    // The name is the one the user sees.
    #expect(report.matched == [.kick: "Kick.wav", .openHat: "Thing.wav"])
    #expect(report.kit.name == "Open Hats")
    #expect(f.kitFolders() == ["open-hats"])
    #expect(KitLoader.loadAll(from: kitsLink, sampleRate: 48_000).map(\.id) == ["open-hats"])
}

@Test func oldLeftoversAreRemoved() throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    let files = FileManager.default
    func age(_ name: String, days: Double) throws {
        let date = Date(timeIntervalSinceNow: -days * 86_400)
        try files.setAttributes([.modificationDate: date], ofItemAtPath: f.kits.appendingPathComponent(name).path)
    }
    let old = ".import-\(UUID().uuidString)", new = ".import-\(UUID().uuidString)"
    let file = ".import-\(UUID().uuidString)"
    for (name, days) in [(old, 2.0), (new, 0.5), (".import-old", 2), (".other", 2), ("import-mine", 2)] {
        let url = f.kits.appendingPathComponent(name)
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        try Data([1]).write(to: url.appendingPathComponent("kick.caf"))
        try age(name, days: days)
    }
    try Data([1]).write(to: f.kits.appendingPathComponent(file))
    try age(file, days: 2)
    _ = try f.run()
    #expect(Set(f.kitFolders()) == [new, file, ".import-old", ".other", "import-mine", "my-kit"])
}

@Test func aBrokenLinkInTheWayTakesUpItsName() throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    let files = FileManager.default
    try files.createDirectory(at: f.kits, withIntermediateDirectories: true)
    try files.createSymbolicLink(at: f.kits.appendingPathComponent("my-kit"),
                                 withDestinationURL: f.root.appendingPathComponent("gone"))
    #expect(try f.run().kit.id == "my-kit-2")
    #expect(f.kitFolders() == ["my-kit", "my-kit-2"])
}

@Test func aSaveThatFailsHalfwayLeavesNothing() throws {
    let f = try Folders()
    let good = SampleBuffer(frames: [0.5], sampleRate: 48_000)
    let unwritable = SampleBuffer(frames: [], sampleRate: 48_000)
    #expect(throws: (any Error).self) {
        try KitImporter.save([.kick: good, .snare: unwritable], name: "K", in: f.kits)
    }
    #expect(FileManager.default.fileExists(atPath: f.kits.path))
    #expect(f.kitFolders() == [])
}

@Test func sameNameTwiceGivesTwoKits() throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    let first = try f.run(name: "Dry Kit!").kit, second = try f.run(name: "dry kit").kit
    #expect([first.id, second.id] == ["dry-kit", "dry-kit-2"])
    #expect([first.name, second.name] == ["Dry Kit!", "dry kit"])
    #expect(f.kitFolders() == ["dry-kit", "dry-kit-2"])
    #expect(KitLoader.loadAll(from: f.kits, sampleRate: 48_000).map(\.id) == ["dry-kit-2", "dry-kit"])
}

@Test(arguments: [("Synth", "synth-2"), ("../Été / 90s", "ete-90s"), ("🥁", "kit"), ("  ", "source"),
                  (String(repeating: "a", count: 59) + " b", String(repeating: "a", count: 59))])
func kitIDsAreSafeFolderNames(name: String, id: String) throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    #expect(try f.run(name: name).kit.id == id)
    #expect(f.kitFolders() == [id])
}

@Test func theKitIsSavedAsDescribed() throws {
    let f = try Folders()
    try f.audio("Kick.wav")
    try f.audio("OH Open Hat.wav")
    _ = try f.run()
    let folder = f.kits.appendingPathComponent("my-kit")
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        == ["kick.caf", "kit.json", "openHat.caf"])
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("kit.json")))
    #expect(json as? NSDictionary
        == ["id": "my-kit", "name": "My kit", "roles": ["kick": "kick.caf", "openHat": "openHat.caf"]])
}

// MARK: - Conversion

@Test func importConvertsAndTrims() throws {
    let f = try Folders()
    try f.audio("kick.wav", rate: 96_000, channels: 2, frames: 960_000, sine(1_000, rate: 96_000))
    let report = try f.run()
    let kick = try #require(report.kit.samples[.kick])
    #expect(kick.sampleRate == 48_000)
    #expect(kick.frames.count == 4 * 48_000)
    #expect(report.warnings == ["kick.wav trimmed to 4 s"])
    // Still the same sine, at the same place, up to the fade.
    let worst = (200..<190_000).map { abs(kick.frames[$0] - sine(1_000, rate: 48_000)(0, $0)) }.max()!
    #expect(worst < 0.001)
    #expect(kick.frames.last == 0)
    #expect(peak(kick.frames.suffix(24)) < 0.02)
    let saved = try AVAudioFile(forReading: f.kits.appendingPathComponent("my-kit/kick.caf"))
    #expect(saved.length == 192_000)
    #expect(saved.fileFormat.channelCount == 1)
    #expect(saved.fileFormat.sampleRate == 48_000)
}

@Test func aFileOfExactlyFourSecondsIsLeftAlone() throws {
    let f = try Folders()
    try f.audio("kick.wav", rate: 44_100, frames: 176_400)
    try f.audio("snare.wav", frames: 192_000)
    let report = try f.run()
    #expect(report.warnings == [])
    #expect(report.kit.samples[.kick]?.frames.count == 192_000)
    #expect(report.kit.samples[.snare]?.frames.count == 192_000)
}

@Test(arguments: [44_100.0, 48_000, 96_000, 22_050], [44_100.0, 48_000])
func conversionKeepsTimeAndLength(from: Double, to: Double) throws {
    let f = try Folders()
    let hit = Int(from / 10), frames = Int(from / 2)
    // The quiet tick at the start keeps the silence after it from being cut.
    try f.audio("kick.wav", rate: from, frames: frames) { _, i in i == hit ? 0.9 : i == 0 ? 0.1 : 0 }
    // A drum that starts at once, at full level.
    try f.audio("snare.wav", rate: from, frames: frames) { _, i in Float(0.8 * cos(2 * .pi * 500 * Double(i) / from)) }
    let kit = try f.run(sampleRate: to).kit
    let kick = try #require(kit.samples[.kick]).frames, snare = try #require(kit.samples[.snare]).frames
    #expect(kick.count == Int(to / 2))
    #expect(snare.count == Int(to / 2))
    let loudest = try #require(kick.indices.max { abs(kick[$0]) < abs(kick[$1]) })
    #expect(abs(Double(loudest) / to - 0.1) < 0.0001)
    #expect(peak(snare.prefix(Int(to / 1_000))) > 0.7)
    #expect(peak(snare.suffix(Int(to / 125)).prefix(Int(to / 500))) > 0.7)
}

@Test func nothingAboveHearingFoldsBack() throws {
    let f = try Folders()
    // 30 kHz would come back as 18 kHz.
    try f.audio("kick.wav", rate: 96_000, frames: 96_000) { _, i in
        sine(1_000, rate: 96_000, level: 0.3)(0, i) + sine(30_000, rate: 96_000, level: 0.6)(0, i)
    }
    let kick = try #require(try f.run().kit.samples[.kick]).frames
    let worst = (1_000..<47_000).map { abs(kick[$0] - sine(1_000, rate: 48_000, level: 0.3)(0, $0)) }.max()!
    #expect(worst < 0.0003)
}

@Test func channelsAreAveraged() throws {
    let f = try Folders()
    try f.audio("kick.wav", channels: 2) { channel, _ in channel == 0 ? 0.9 : 0.5 }
    try f.audio("snare.aif", channels: 2) { _, _ in 0.99 }
    let kit = try f.run().kit
    #expect(kit.samples[.kick]!.frames.prefix(4_000).allSatisfy { abs($0 - 0.7) < 0.0001 })
    #expect(kit.samples[.snare]!.frames.prefix(4_000).allSatisfy { abs($0 - 0.99) < 0.0001 })
}

@Test func compressedFilesStartOnTime() throws {
    let f = try Folders()
    // The tick comes 100 ms before the sound.
    try f.audio("kick.m4a", rate: 44_100, frames: 22_050) { _, i in
        i < 4_410 ? (i < 20 ? 0.3 : 0) : sine(1_000, rate: 44_100)(0, i)
    }
    let kick = try #require(try f.run().kit.samples[.kick]).frames
    let tick = try #require(kick.firstIndex { abs($0) > 0.1 })
    let onset = try #require(kick[(tick + 2_400)...].firstIndex { abs($0) > 0.2 })
    #expect(abs(Double(onset - tick) / 48_000 - 0.1) < 0.001)
}

// MARK: - Silence before the sound

@Test(arguments: [44_100.0, 48_000])
func silenceBeforeTheSoundIsCut(rate: Double) throws {
    let f = try Folders()
    let silence = Int(rate * 0.35)
    // Silence as recorded: a little noise, 60 dB below the sound.
    try f.audio("kick.wav", rate: rate, frames: Int(rate)) { _, i in
        i < silence ? (i % 2 == 0 ? 0.0005 : -0.0005) : Float(0.5 * cos(2 * .pi * 500 * Double(i - silence) / rate))
    }
    let report = try f.run()
    #expect(report.warnings == ["kick.wav had 349 ms of silence at the start, which was cut"])
    let kick = try #require(report.kit.samples[.kick]).frames
    #expect(abs(kick.count - Int(48_000 * 0.651)) <= 2)
    // 1 ms before the sound, then the sound at full level.
    let onset = try #require(kick.firstIndex { abs($0) > 0.2 })
    #expect((46...50).contains(onset))
    #expect(abs(kick[0]) < 0.0001)
    #expect(peak(kick[48..<96]) > 0.48)
}

@Test func shortSilenceIsCutWithoutAWarning() throws {
    let f = try Folders()
    try f.audio("kick.wav", frames: 9_600) { _, i in i < 960 ? 0 : 0.5 }
    let report = try f.run()
    #expect(report.warnings == [])
    #expect(report.kit.samples[.kick]?.frames.count == 9_600 - 960 + 48)
}

@Test func aSlowAttackIsKept() throws {
    let f = try Folders()
    // Swells for a second and reaches -50 dB after 3 ms.
    let swell: (Int, Int) -> Float = { _, i in 0.5 * min(1, Float(i) / 48_000) * (i % 2 == 0 ? 1 : -1) }
    try f.audio("crash.wav", frames: 96_000, floats: true, swell)
    let report = try f.run()
    #expect(report.warnings == [])
    let crash = try #require(report.kit.samples[.crash]).frames
    let cut = 96_000 - crash.count
    #expect((96...110).contains(cut))
    #expect((48..<90_000).allSatisfy { crash[$0] == swell(0, $0 + cut) })
}

@Test func fourSecondsCountFromTheSound() throws {
    let f = try Folders()
    try f.audio("kick.wav", rate: 8_000, frames: 8_000 * 15) { _, i in i < 8_000 * 9 ? 0 : 0.5 }
    let report = try f.run()
    #expect(report.kit.samples[.kick]?.frames.count == 192_000)
    #expect(report.kit.samples[.kick].map { peak($0.frames.suffix(4_800)) } ?? 0 > 0.4)
    #expect(report.warnings
        == ["kick.wav had 8999 ms of silence at the start, which was cut", "kick.wav trimmed to 4 s"])
}

// MARK: - Loading

@Test func loadAllFindsImportedKit() throws {
    let f = try Folders()
    try f.audio("Kick.wav", rate: 44_100, channels: 2, frames: 44_100, sine(200, rate: 44_100))
    try f.audio("Snare.wav", frames: 300_000)
    let imported = try f.run().kit
    let loaded = KitLoader.loadAll(from: f.kits, sampleRate: 48_000)
    #expect(loaded.map(\.id) == [imported.id])
    #expect(loaded.map(\.name) == ["My kit"])
    #expect(loaded.first?.samples == imported.samples)

    let other = try #require(KitLoader.loadAll(from: f.kits, sampleRate: 44_100).first)
    #expect(other.samples[.kick]?.sampleRate == 44_100)
    #expect(other.samples[.kick]?.frames.count == 44_100)
    #expect(other.samples[.snare]?.frames.count == 176_400)
}

@Test func loadAllSkipsBrokenKitsAndSortsByName() throws {
    let f = try Folders()
    #expect(KitLoader.loadAll(from: f.kits, sampleRate: 48_000).isEmpty)
    try f.audio("Kick.wav")
    try f.audio("Snare.wav")
    for name in ["Kit 10", "Kit 2", "apple", "No json", "Bad json", "No sounds", "One sound", "Outside",
                 "Linked"] {
        _ = try f.run(name: name)
    }
    let files = FileManager.default
    func url(_ path: String) -> URL { f.kits.appendingPathComponent(path) }
    try files.removeItem(at: url("no-json/kit.json"))
    try Data("{".utf8).write(to: url("bad-json/kit.json"))
    for sound in ["kick.caf", "snare.caf"] { try Data().write(to: url("no-sounds/\(sound)")) }
    try Data().write(to: url("one-sound/kick.caf"))
    try Data(#"{"id":"outside","name":"Outside","roles":{"kick":"../apple/kick.caf","gong":"kick.caf"}}"#.utf8)
        .write(to: url("outside/kit.json"))
    try files.removeItem(at: url("linked/kick.caf"))
    try files.createSymbolicLink(at: url("linked/kick.caf"), withDestinationURL: url("apple/kick.caf"))
    // Copied in Finder: the ID inside is the old one.
    try files.copyItem(at: url("apple"), to: url("a copy"))
    try files.copyItem(at: url("apple"), to: url(".import-left-behind"))
    try Data().write(to: url("stray.txt"))

    let kits = KitLoader.loadAll(from: f.kits, sampleRate: 48_000)
    #expect(kits.map(\.name) == ["apple", "Kit 2", "Kit 10", "Linked", "One sound"])
    #expect(kits.map(\.id) == ["apple", "kit-2", "kit-10", "linked", "one-sound"])
    #expect(kits[3].samples.keys.map(\.rawValue) == ["snare"])
    #expect(kits.last?.samples.keys.map(\.rawValue) == ["snare"])
}
