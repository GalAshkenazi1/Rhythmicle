import Foundation
import Testing
@testable import DrumCore

@Test func fifteenPresetsInSpecOrder() throws {
    #expect(try PresetLibrary.load().map(\.name) == ["House", "Reggaeton", "Boom bap", "Trap", "UK garage",
        "Drum and bass", "Amen break", "Funk", "Rumba clave 3-2", "Rock", "Reggae one drop", "Son clave 3-2",
        "Bossa nova", "6/8 bell", "Polyrhythm 3:4:5"])
}
func ring(_ id: String, _ voice: VoiceRole, steps: Int = 16) throws -> Ring {
    try PresetLibrary.load().first { $0.id == id }!.makeSong().boxes[0].rings.first { $0.voice == voice && $0.stepCount == steps }!
}
@Test func reggaetonDembow() throws { #expect(try ring("reggaeton", .snare).hits.map(\.step) == [3, 6, 11, 14]) }
@Test func amenBreak() throws {
    #expect(try ring("amen", .kick).hits.map(\.step) == [0, 2, 10, 11])
    #expect(try ring("amen", .snare).hits.map(\.step) == [4, 7, 9, 12, 15])
}
@Test func trapHasHatRoll() throws {
    #expect(try ring("trap", .closedHat, steps: 24).hits.map(\.step) == [22, 23])
    #expect(try ring("trap", .closedHat).hits.map(\.step) == Array(0...14))
}
@Test func houseHatsSkipOpenHatSteps() throws {
    #expect(try ring("house", .closedHat).hits.map(\.step) == [0, 1, 3, 4, 5, 7, 8, 9, 11, 12, 13, 15])
    #expect(try ring("house", .openHat).hits.map(\.step) == [2, 6, 10, 14])
}
@Test func ukGarageSwingsOnlyItsHats() throws {
    let hits = try #require(try PresetLibrary.load().first { $0.id == "uk-garage" }).makeSong().boxes[0].ringHits()
    for (voice, beats) in [(VoiceRole.closedHat, [0.6, 1.6, 2.6, 3.6]), (.kick, [0, 2.5]), (.snare, [1, 3])] {
        let sounding = hits.filter { $0.voice == voice }.map(\.beat)
        #expect(sounding.count == beats.count, "\(voice)")
        #expect(zip(sounding, beats).allSatisfy { abs($0 - $1) < 1e-9 }, "\(voice): \(sounding)")
    }
}
@Test func hatsAreDotsKicksAreShapes() throws {
    #expect(try ring("dnb", .closedHat).style == .dots); #expect(try ring("dnb", .kick).style == .shape)
}
@Test func kickIsOutermost() throws {
    for p in try PresetLibrary.load() where p.makeSong().boxes[0].rings.contains(where: { $0.voice == .kick }) {
        #expect(p.makeSong().boxes[0].rings[0].voice == .kick, "\(p.name)")
    }
}
@Test func everyPresetHasGenreAndTint() throws {
    for p in try PresetLibrary.load() { #expect(!p.genre.isEmpty); #expect(p.makeSong().boxes[0].tint != nil) }
}
@Test func everyPresetValidates() throws { for p in try PresetLibrary.load() { #expect(p.makeSong().validate().isEmpty, "\(p.name)") } }
@Test func rumbaClave() throws {
    let s = try PresetLibrary.load().first { $0.id == "rumba-clave" }!.makeSong()
    #expect(s.boxes[0].rings.first { $0.voice == .clave }!.hits.map(\.step) == [0, 3, 7, 10, 12])
}
@Test func bembeIsTwelveEight() throws {
    let s = try PresetLibrary.load().first { $0.id == "bembe" }!.makeSong()
    #expect(s.boxes[0].meter == Meter(12, 8)); #expect(s.boxes[0].rings.allSatisfy { $0.stepCount == 12 })
}
@Test func polyrhythmStepCounts() throws {
    let s = try PresetLibrary.load().first { $0.id == "poly-345" }!.makeSong()
    #expect(s.boxes[0].rings.map(\.stepCount) == [3, 4, 5])
}
@Test func makeSongGivesFreshIDs() throws {
    let p = try PresetLibrary.load()[0]; #expect(p.makeSong().id != p.makeSong().id)
}

// MARK: - The whole of spec section 11, typed from its table

private struct ExpectedRing: Equatable {
    var voice: VoiceRole
    var steps: Int
    var hits: [Int]
    var velocities: [Double]
    var style: RingStyle
}

private struct ExpectedPreset {
    var id: String
    var genre: String
    var meter = Meter(4, 4)
    var bpm: Double
    var swing = 0.5
    var tint: UInt32
    var rings: [ExpectedRing]
}

/// `quiet` lists the steps that differ from the ring's velocity `v`.
private func expect(_ voice: VoiceRole, _ steps: Int, _ hits: [Int], v: Double = 1, quiet: [Int: Double] = [:],
                    _ style: RingStyle = .shape) -> ExpectedRing {
    ExpectedRing(voice: voice, steps: steps, hits: hits, velocities: hits.map { quiet[$0] ?? v }, style: style)
}

private let eighths = [0, 2, 4, 6, 8, 10, 12, 14]

private let specTable: [ExpectedPreset] = [
    ExpectedPreset(id: "house", genre: "house", bpm: 124, tint: 0x12264A, rings: [
        expect(.kick, 16, [0, 4, 8, 12]),
        expect(.clap, 16, [4, 12]),
        expect(.closedHat, 16, [0, 1, 3, 4, 5, 7, 8, 9, 11, 12, 13, 15], v: 0.6, .dots),
        expect(.openHat, 16, [2, 6, 10, 14], .dots),
    ]),
    ExpectedPreset(id: "reggaeton", genre: "dembow", bpm: 95, tint: 0x3D2A0C, rings: [
        expect(.kick, 16, [0, 4, 8, 12]),
        expect(.snare, 16, [3, 6, 11, 14]),
        expect(.closedHat, 16, eighths, .dots),
    ]),
    ExpectedPreset(id: "boom-bap", genre: "hip-hop", bpm: 90, swing: 0.58, tint: 0x3E1C10, rings: [
        expect(.kick, 16, [0, 7, 10]),
        expect(.snare, 16, [4, 12]),
        expect(.closedHat, 16, eighths, .dots),
    ]),
    ExpectedPreset(id: "trap", genre: "trap", bpm: 70, tint: 0x2A1640, rings: [
        expect(.kick, 16, [0, 3, 10]),
        expect(.clap, 16, [4, 12]),
        expect(.closedHat, 16, Array(0...14), v: 0.7, .dots),
        expect(.closedHat, 24, [22, 23], v: 0.6, .dots),
    ]),
    ExpectedPreset(id: "uk-garage", genre: "2-step", bpm: 130, swing: 0.6, tint: 0x10301F, rings: [
        expect(.kick, 16, [0, 10]),
        expect(.snare, 16, [4, 12]),
        expect(.closedHat, 8, [1, 3, 5, 7], .dots),
    ]),
    ExpectedPreset(id: "dnb", genre: "drum and bass", bpm: 174, tint: 0x0E2C38, rings: [
        expect(.kick, 16, [0, 10]),
        expect(.snare, 16, [4, 12]),
        expect(.closedHat, 16, eighths, .dots),
    ]),
    ExpectedPreset(id: "amen", genre: "jungle", bpm: 165, tint: 0x3A1020, rings: [
        expect(.kick, 16, [0, 2, 10, 11]),
        expect(.snare, 16, [4, 7, 9, 12, 15]),
        expect(.ride, 16, eighths, .dots),
    ]),
    ExpectedPreset(id: "funk", genre: "breakbeat", bpm: 100, tint: 0x0F2038, rings: [
        expect(.kick, 16, [0, 2, 10, 13]),
        expect(.snare, 16, [4, 7, 9, 12, 15], quiet: [7: 0.4, 9: 0.4, 15: 0.4]),
        expect(.closedHat, 16, [0, 1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15],
               quiet: [1: 0.5, 3: 0.5, 5: 0.5, 9: 0.5, 11: 0.5, 13: 0.5, 15: 0.5], .dots),
        expect(.openHat, 16, [7], .dots),
    ]),
    ExpectedPreset(id: "rumba-clave", genre: "clave", bpm: 100, tint: 0x3A1030, rings: [
        expect(.clave, 16, [0, 3, 7, 10, 12]),
        expect(.rim, 16, [3, 6, 11, 14], v: 0.7),
        expect(.tomLow, 16, [3, 4, 8, 10], v: 0.7),
    ]),
    ExpectedPreset(id: "rock", genre: "rock", bpm: 110, tint: 0x1C2230, rings: [
        expect(.kick, 16, [0, 8, 10]),
        expect(.snare, 16, [4, 12]),
        expect(.closedHat, 16, eighths, .dots),
    ]),
    ExpectedPreset(id: "one-drop", genre: "reggae", bpm: 76, swing: 0.62, tint: 0x12301E, rings: [
        expect(.kick, 16, [8]),
        expect(.rim, 16, [8]),
        expect(.closedHat, 16, eighths, .dots),
    ]),
    ExpectedPreset(id: "son-clave", genre: "clave", bpm: 100, tint: 0x3A1030, rings: [
        expect(.kick, 16, [3, 8, 11]),
        expect(.clave, 16, [0, 3, 6, 10, 12]),
    ]),
    ExpectedPreset(id: "bossa", genre: "bossa nova", bpm: 130, tint: 0x2A2E12, rings: [
        expect(.kick, 16, [0, 3, 4, 7, 8, 11, 12, 15]),
        expect(.rim, 16, [0, 3, 6, 10, 13]),
        expect(.closedHat, 16, eighths, .dots),
    ]),
    ExpectedPreset(id: "bembe", genre: "bembé", meter: Meter(12, 8), bpm: 110, tint: 0x3A2A10, rings: [
        expect(.kick, 12, [0, 3, 6, 9]),
        expect(.cowbell, 12, [0, 2, 4, 5, 7, 9, 11]),
        expect(.shaker, 12, Array(0...11), v: 0.5, .dots),
    ]),
    ExpectedPreset(id: "poly-345", genre: "polyrhythm", bpm: 90, tint: 0x1E1A44, rings: [
        expect(.cowbell, 3, [0, 1, 2]),
        expect(.clave, 4, [0, 1, 2, 3]),
        expect(.rim, 5, [0, 1, 2, 3, 4]),
    ]),
]

@Test func everyPresetMatchesTheSpecTable() throws {
    let presets = try PresetLibrary.load()
    #expect(presets.map(\.id) == specTable.map(\.id))
    for (preset, expected) in zip(presets, specTable) {
        let song = preset.makeSong()
        #expect(preset.genre == expected.genre, "\(expected.id)")
        #expect(song.name == preset.name, "\(expected.id)")
        #expect(song.bpm == expected.bpm, "\(expected.id)")
        try #require(song.boxes.count == 1)
        let box = song.boxes[0]
        #expect(box.name == "A", "\(expected.id)")
        #expect(box.meter == expected.meter, "\(expected.id)")
        #expect(box.bpmOverride == nil, "\(expected.id)")
        #expect(box.feel == Feel(swing: expected.swing), "\(expected.id)")
        #expect(box.tint == expected.tint, "\(expected.id)")
        let rings = box.rings.map {
            ExpectedRing(voice: $0.voice, steps: $0.stepCount, hits: $0.hits.map(\.step),
                         velocities: $0.hits.map(\.velocity), style: $0.style)
        }
        #expect(rings == expected.rings, "\(expected.id)")
        #expect(box.rings.flatMap(\.hits).allSatisfy { $0.offset == 0 }, "\(expected.id)")
    }
}

@Test func makeSongSharesNoIDsAndChainsItsBoxOnce() throws {
    for preset in try PresetLibrary.load() {
        let songs = [preset.makeSong(), preset.makeSong()]
        let ids = songs.flatMap { song in
            [song.id] + song.chain.map(\.id) + song.boxes.flatMap { box in [box.id] + box.rings.map(\.id) }
        }
        #expect(Set(ids).count == ids.count, "\(preset.id)")
        for song in songs {
            #expect(song.chain.map(\.boxID) == song.boxes.map(\.id), "\(preset.id)")
            #expect(song.chain.map(\.repeats) == [1], "\(preset.id)")
        }
    }
}

// MARK: - Decoding

/// A one-preset library; each argument replaces one good JSON value.
private func library(id: String = "x", meter: String = "4/4", bpm: String = "100", swing: String = "0.5",
                     tint: String = "102030", ring: String = #"{"voice":"kick","steps":16,"hits":[0]}"#) -> Data {
    Data("""
    [{"id":"\(id)","name":"X","genre":"x","meter":"\(meter)","bpm":\(bpm),"swing":\(swing),"tint":"\(tint)",
      "rings":[\(ring)]}]
    """.utf8)
}

@Test func softAddsAndOverridesHitsAndStyleCanBeSet() throws {
    let json = #"{"voice":"kick","steps":8,"hits":[0,4],"velocity":0.8,"soft":{"4":0.3,"6":0.2},"style":"dots"}"#
    let ring = try PresetLibrary.decode(library(ring: json))[0].makeSong().boxes[0].rings[0]
    #expect(ring.hits == [Hit(step: 0, velocity: 0.8), Hit(step: 4, velocity: 0.3), Hit(step: 6, velocity: 0.2)])
    #expect(ring.style == .dots)
}

@Test(arguments: [
    library(meter: "4/5"), library(meter: "four"),
    library(bpm: "20"), library(swing: "0.8"),
    library(tint: "12345"), library(tint: "GG0000"), library(tint: "+12345"), library(tint: "1234567"),
    library(ring: ""),
    library(ring: #"{"voice":"gong","steps":16,"hits":[0]}"#),
    library(ring: #"{"voice":"kick","steps":16,"hits":[0],"style":"stars"}"#),
    library(ring: #"{"voice":"kick","steps":33,"hits":[0]}"#),
    library(ring: #"{"voice":"kick","steps":1,"hits":[0]}"#),
    library(ring: #"{"voice":"kick","steps":16,"hits":[16]}"#),
    library(ring: #"{"voice":"kick","steps":16,"hits":[-1]}"#),
    library(ring: #"{"voice":"kick","steps":16,"hits":[3,3]}"#),
    library(ring: #"{"voice":"kick","steps":16,"hits":[0],"velocity":1.5}"#),
    library(ring: #"{"voice":"kick","steps":16,"hits":[0],"soft":{"16":0.4}}"#),
    library(ring: #"{"voice":"kick","steps":16,"hits":[0],"soft":{"two":0.4}}"#),
    library(ring: #"{"voice":"kick","steps":16,"hits":[0],"soft":{"2":0.01}}"#),
    Data("not json".utf8),
])
func badPresetsAreRefused(_ data: Data) throws {
    _ = try PresetLibrary.decode(library())
    #expect(throws: (any Error).self) { try PresetLibrary.decode(data) }
}

@Test func duplicatePresetIDsAreRefused() throws {
    let one = String(decoding: library(), as: UTF8.self).dropFirst().dropLast()
    #expect(throws: PresetError.self) { try PresetLibrary.decode(Data("[\(one),\(one)]".utf8)) }
}
