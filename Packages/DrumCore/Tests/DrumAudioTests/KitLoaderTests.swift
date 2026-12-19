import AVFAudio
import DrumCore
import Foundation
import Testing
@testable import DrumAudio

@Suite struct KitLoaderTests {
    private let kits = FileManager.default.temporaryDirectory.appendingPathComponent("KitLoaderTests-\(UUID())")

    /// A kit folder as the importer leaves it, with one sound if it gets any.
    private func save(_ folder: String, id: String? = nil, name: String, sound: Bool = true) throws {
        let url = kits.appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let manifest = KitManifest(id: id ?? folder, name: name, roles: ["kick": "kick.caf"])
        try JSONEncoder().encode(manifest).write(to: url.appendingPathComponent(KitManifest.filename))
        guard sound else { return }
        // Plain PCM, so that the kit can be made without the importer.
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800)!
        buffer.frameLength = 4_800
        for index in 0..<4_800 { buffer.floatChannelData![0][index] = 0.5 }
        try AVAudioFile(forWriting: url.appendingPathComponent("kick.caf"), settings: format.settings).write(from: buffer)
    }

    @Test func listReadsOnlyTheDescriptions() throws {
        defer { try? FileManager.default.removeItem(at: kits) }
        #expect(KitLoader.list(in: kits).isEmpty)
        try save("kit-10", name: "Kit 10", sound: false)
        try save("kit-2", name: "Kit 2", sound: false)
        try save("copy of kit-2", id: "kit-2", name: "Kit 2", sound: false)
        try save(SynthKit.id, name: "Not the built-in one")
        #expect(KitLoader.list(in: kits) == [KitInfo(id: "kit-2", name: "Kit 2"), KitInfo(id: "kit-10", name: "Kit 10")])
    }

    @Test func loadsOneKitAtTheRateAskedFor() throws {
        defer { try? FileManager.default.removeItem(at: kits) }
        try save("dry", name: "Dry")
        try save("silent", name: "Silent", sound: false)
        let kit = try #require(KitLoader.load(id: "dry", from: kits, sampleRate: 44_100))
        #expect(kit.id == "dry" && kit.name == "Dry")
        #expect(kit.samples[.kick]?.sampleRate == 44_100 && kit.samples[.kick]?.frames.count == 4_410)
        #expect(KitLoader.load(id: "silent", from: kits, sampleRate: 48_000) == nil)
        #expect(KitLoader.load(id: "gone", from: kits, sampleRate: 48_000) == nil)
    }

    /// The ID comes from a song file, which can say anything.
    @Test(arguments: ["", ".", "..", "../kits/dry", "dry/", "/", SynthKit.id, ".hidden"])
    func strangeIDsFindNothing(id: String) throws {
        defer { try? FileManager.default.removeItem(at: kits) }
        try save("dry", name: "Dry")
        try save(".hidden", name: "Hidden")
        try save(SynthKit.id, name: "Not the built-in one")
        #expect(KitLoader.load(id: id, from: kits, sampleRate: 48_000) == nil)
    }
}
