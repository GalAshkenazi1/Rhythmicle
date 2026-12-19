import Foundation
import Testing
@testable import DrumCore

/// Boxes with the given names, each with empty kick, snare and closed hat rings, and one chain entry per box.
private func makeSong(_ names: String = "A") -> Song {
    let boxes = names.map { name in
        Box(name: String(name), meter: Meter(4, 4),
            rings: [.kick, .snare, .closedHat].map { Ring(voice: $0, stepCount: 16) })
    }
    return Song(name: "T", bpm: 100, boxes: boxes, chain: boxes.map { ChainEntry(boxID: $0.id, repeats: 1) })
}

private extension Song {
    func id(_ name: String) -> UUID { boxes.first { $0.name == name }!.id }
    var boxNames: String { boxes.map(\.name).joined() }
    var chainNames: String { chain.map { box($0.boxID)?.name ?? "?" }.joined() }
}

// MARK: Song

@Test func renameTrimsAndIgnoresBlankNames() {
    var song = makeSong()
    song.rename(to: "  Night groove \n")
    #expect(song.name == "Night groove")
    for blank in ["", "  ", "\n\t"] { song.rename(to: blank) }
    #expect(song.name == "Night groove")
    #expect(song.validate().isEmpty)
}

@Test(arguments: [(90, 90), (0, 30), (1e300, 300), (.infinity, 300), (-.infinity, 30), (.nan, 120)]
      as [(Double, Double)])
func setBPMClampsAndSkipsNaN(value: Double, expected: Double) {
    var song = makeSong()
    song.setBPM(120)
    song.setBPM(value)
    #expect(song.bpm == expected)
    #expect(song.validate().isEmpty)
}

@Test(arguments: [(0, 0), (1, 1), (2, 2), (-1, 0), (3, 2), (Int.min, 0), (Int.max, 2)])
func setCountInBarsClamps(value: Int, expected: Int) {
    var song = makeSong()
    song.setCountInBars(value)
    #expect(song.countInBars == expected)
    #expect(song.validate().isEmpty)
}

@Test func setTempoTrainerClampsAndSkipsNaN() {
    var song = makeSong()
    let good = TempoTrainer(isOn: true, stepBPM: 3, everyLoops: 8, targetBPM: 140)
    song.setTempoTrainer(good)
    #expect(song.tempoTrainer == good)
    song.setTempoTrainer(TempoTrainer(isOn: false, stepBPM: .nan, everyLoops: 2, targetBPM: .nan))
    #expect(song.tempoTrainer == TempoTrainer(isOn: false, stepBPM: 3, everyLoops: 2, targetBPM: 140))
    song.setTempoTrainer(TempoTrainer(isOn: true, stepBPM: 0, everyLoops: 0, targetBPM: 0))
    #expect(song.tempoTrainer == TempoTrainer(isOn: true, stepBPM: 1, everyLoops: 1, targetBPM: 30))
    #expect(song.validate().isEmpty)
    song.setTempoTrainer(TempoTrainer(isOn: true, stepBPM: .infinity, everyLoops: .max, targetBPM: 1e300))
    #expect(song.tempoTrainer == TempoTrainer(isOn: true, stepBPM: 10, everyLoops: 32, targetBPM: 300))
    #expect(song.validate().isEmpty)
}

@Test func setTempoTrainerToNilRemovesIt() {
    var song = makeSong()
    song.setTempoTrainer(TempoTrainer(isOn: true, stepBPM: 3, everyLoops: 8, targetBPM: 140))
    song.setTempoTrainer(nil)
    #expect(song.tempoTrainer == TempoTrainer() && !song.tempoTrainer.isOn)
    #expect(song.validate().isEmpty)
}

@Test func setKitIDChangesTheKit() {
    var song = makeSong()
    song.setKitID("my-kit")
    #expect(song.kitID == "my-kit")
    #expect(song.validate().isEmpty)
}

// MARK: Hits

@Test func toggleHitAddsAndRemoves() {
    var song = makeSong("AB")
    let empty = song
    song.toggleHit(boxID: song.id("B"), ring: 1, step: 4)
    #expect(song.boxes[1].rings[1].hits == [Hit(step: 4)])
    #expect(song.boxes[0] == empty.boxes[0])
    #expect(song.validate().isEmpty)
    song.toggleHit(boxID: song.id("B"), ring: 1, step: 4)
    #expect(song == empty)
}

@Test func setVelocityChangesAnExistingHit() {
    var song = makeSong()
    let id = song.id("A")
    song.toggleHit(boxID: id, ring: 0, step: 3)
    song.setVelocity(0.4, boxID: id, ring: 0, step: 3)
    #expect(song.boxes[0].rings[0].hits == [Hit(step: 3, velocity: 0.4)])
    song.setVelocity(.nan, boxID: id, ring: 0, step: 3)
    #expect(song.boxes[0].rings[0].hits == [Hit(step: 3, velocity: 0.4)])
    song.setVelocity(7, boxID: id, ring: 0, step: 3)
    #expect(song.boxes[0].rings[0].hits == [Hit(step: 3, velocity: 1)])
    song.setVelocity(0.4, boxID: id, ring: 0, step: 5)
    #expect(song.boxes[0].rings[0].hits.count == 1)
    #expect(song.validate().isEmpty)
}

@Test func upsertHitInsertsAndReplaces() {
    var song = makeSong()
    let id = song.id("A")
    song.upsertHit(Hit(step: 2, velocity: 0.9), boxID: id, ring: 2)
    song.upsertHit(Hit(step: 2, velocity: 0.5, offset: 0.25), boxID: id, ring: 2)
    let kept = [Hit(step: 2, velocity: 0.5, offset: 0.25)]
    #expect(song.boxes[0].rings[2].hits == kept)
    song.upsertHit(Hit(step: 2, velocity: .nan), boxID: id, ring: 2)
    song.upsertHit(Hit(step: 2, offset: .nan), boxID: id, ring: 2)
    song.upsertHit(Hit(step: 16), boxID: id, ring: 2)
    #expect(song.boxes[0].rings[2].hits == kept)
    #expect(song.validate().isEmpty)
}

// MARK: Rings

@Test func setStepCountRemapsHits() {
    var song = makeSong()
    let id = song.id("A")
    song.toggleHit(boxID: id, ring: 0, step: 8)
    song.setStepCount(4, boxID: id, ring: 0)
    #expect(song.boxes[0].rings.map(\.stepCount) == [4, 16, 16])
    #expect(song.boxes[0].rings[0].hits == [Hit(step: 2)])
    song.setStepCount(1000, boxID: id, ring: 0)
    #expect(song.boxes[0].rings[0].stepCount == 32)
    #expect(song.validate().isEmpty)
}

@Test func addRingGoesInnermost() {
    var song = makeSong()
    let added = song.addRing(voice: .cowbell, boxID: song.id("A"))
    #expect(added)
    #expect(song.boxes[0].rings.map(\.voice) == [.kick, .snare, .closedHat, .cowbell])
    #expect(song.boxes[0].rings[3].stepCount == 16 && song.boxes[0].rings[3].hits.isEmpty)
    #expect(song.validate().isEmpty)
}

@Test func addRingStopsAtEight() {
    var song = makeSong()
    let id = song.id("A")
    let added = (0..<6).map { _ in song.addRing(voice: .ride, boxID: id) }
    #expect(added == [true, true, true, true, true, false])
    #expect(song.boxes[0].rings.count == 8)
    #expect(song.validate().isEmpty)
}

@Test func removeRingKeepsTheLastOne() {
    var song = makeSong()
    let id = song.id("A")
    let removed = [1, 0, 0].map { song.removeRing(at: $0, boxID: id) }
    #expect(removed == [true, true, false])
    #expect(song.boxes[0].rings.map(\.voice) == [.closedHat])
    #expect(song.validate().isEmpty)
}

@Test func replaceRingMatchesByID() {
    var song = makeSong()
    var ring = song.boxes[0].rings[1]
    ring.voice = .clap
    ring.isMuted = true
    song.replaceRing(ring, boxID: song.id("A"))
    #expect(song.boxes[0].rings.map(\.voice) == [.kick, .clap, .closedHat])
    #expect(song.boxes[0].rings[1] == ring)
    let before = song
    song.replaceRing(Ring(voice: .ride, stepCount: 8), boxID: song.id("A"))
    #expect(song == before)
    #expect(song.validate().isEmpty)
}

@Test func setStyleChangesOneRing() {
    var song = makeSong()
    song.setStyle(.dots, boxID: song.id("A"), ring: 0)
    #expect(song.boxes[0].rings.map(\.style) == [.dots, .shape, .dots])
    #expect(song.validate().isEmpty)
}

@Test(arguments: [(0, 2, [VoiceRole.snare, .closedHat, .kick]), (2, 0, [.closedHat, .kick, .snare]),
                  (0, 1, [.snare, .kick, .closedHat]), (1, 1, [.kick, .snare, .closedHat])])
func moveRingTakesTheFinalIndex(from: Int, to: Int, expected: [VoiceRole]) {
    var song = makeSong()
    song.moveRing(from: from, to: to, boxID: song.id("A"))
    #expect(song.boxes[0].rings.map(\.voice) == expected)
    #expect(song.validate().isEmpty)
}

// MARK: Boxes

@Test func addBlankBoxGoesLast() throws {
    var song = makeSong("AB")
    song.setMeter(Meter(7, 8), boxID: song.id("A"))
    song.toggleHit(boxID: song.id("A"), ring: 0, step: 0)
    let chain = song.chain
    let added = song.addBox(duplicating: nil)
    let id = try #require(added)
    #expect(song.boxNames == "ABC" && song.boxes[2].id == id)
    #expect(song.boxes[2].meter == Meter(7, 8))
    #expect(song.boxes[2].rings.map(\.voice) == [.kick, .snare, .closedHat])
    #expect(song.boxes[2].rings.allSatisfy { $0.stepCount == 16 && $0.hits.isEmpty })
    #expect(song.chain == chain)
    #expect(song.validate().isEmpty)
}

@Test func duplicateBoxGoesAfterItsOriginal() throws {
    var song = makeSong("AB")
    let original = song.id("A")
    song.toggleHit(boxID: original, ring: 1, step: 4)
    song.setBPMOverride(80, boxID: original)
    song.setTint(0x112233, boxID: original)
    song.setFeel(Feel(swing: 0.6), boxID: original)
    let chain = song.chain
    let added = song.addBox(duplicating: original)
    let id = try #require(added)
    #expect(song.boxNames == "ACB" && song.boxes[1].id == id)

    // Equal but for the name and the ids, which are all new.
    var copy = song.boxes[1]
    #expect(Set(song.boxes.map(\.id)).count == 3)
    #expect(Set(copy.rings.map(\.id)).isDisjoint(with: song.boxes[0].rings.map(\.id)))
    copy.id = original
    copy.name = "A"
    for index in copy.rings.indices { copy.rings[index].id = song.boxes[0].rings[index].id }
    #expect(copy == song.boxes[0])
    #expect(song.chain == chain)
    #expect(song.validate().isEmpty)
}

@Test func addBoxStopsAtSixteen() {
    var song = makeSong()
    let added = (0..<16).map { _ in song.addBox(duplicating: nil) }
    #expect(added.dropLast().allSatisfy { $0 != nil } && added.last == .some(nil))
    let duplicate = song.addBox(duplicating: song.id("A"))
    #expect(duplicate == nil)
    #expect(song.boxNames == "ABCDEFGHIJKLMNOP")
    #expect(song.validate().isEmpty)
}

@Test func addBoxNamesNextFreeLetter() {
    var song = makeSong("ABC")
    let deleted = song.deleteBox(song.id("B"))
    song.addBox(duplicating: nil)
    #expect(deleted && song.boxNames == "ACB")
    #expect(song.validate().isEmpty)
}

@Test func deleteLastBoxRefused() {
    var song = makeSong()
    let before = song
    let deleted = song.deleteBox(song.id("A"))
    #expect(!deleted && song == before)
    #expect(song.validate().isEmpty)
}

@Test func deleteBoxRemovesChainEntries() {
    var song = makeSong("ABC")
    song.appendChainEntry(boxID: song.id("B"), repeats: 2)
    song.appendChainEntry(boxID: song.id("A"), repeats: 3)
    let deleted = song.deleteBox(song.id("B"))
    #expect(deleted && song.boxNames == "AC" && song.chainNames == "ACA")
    #expect(song.validate().isEmpty)
}

@Test func renameBoxChangesTheName() {
    var song = makeSong("AB")
    song.renameBox(song.id("B"), to: "Chorus")
    #expect(song.boxes.map(\.name) == ["A", "Chorus"])
    #expect(song.validate().isEmpty)
}

@Test func renameBoxTrimsAndIgnoresEmptyNames() {
    var song = makeSong("AB")
    song.renameBox(song.id("B"), to: " Fill\n")
    #expect(song.boxes[1].name == "Fill")
    song.renameBox(song.id("Fill"), to: " \n")
    #expect(song.boxes[1].name == "Fill")
}

@Test func setMeterIgnoresUnsupportedMeters() {
    var song = makeSong()
    let id = song.id("A")
    song.setMeter(Meter(7, 8), boxID: id)
    for meter in [Meter(0, 4), Meter(-4, 4), Meter(4, 0), Meter(4, 3), Meter(33, 4)] {
        song.setMeter(meter, boxID: id)
    }
    #expect(song.boxes[0].meter == Meter(7, 8))
    #expect(song.validate().isEmpty)
}

@Test(arguments: [(90, 90), (1, 30), (1000, 300), (.infinity, 300), (-.infinity, 30), (.nan, 120), (nil, nil)]
      as [(Double?, Double?)])
func setBPMOverrideClampsAndClears(value: Double?, expected: Double?) {
    var song = makeSong()
    song.setBPMOverride(120, boxID: song.id("A"))
    song.setBPMOverride(value, boxID: song.id("A"))
    #expect(song.boxes[0].bpmOverride == expected)
    #expect(song.validate().isEmpty)
}

@Test func setFeelClampsAndSkipsNaN() {
    var song = makeSong()
    let id = song.id("A")
    song.setFeel(Feel(swing: 0.6, humanizeTiming: 0.2, humanizeVelocity: 0.3), boxID: id)
    #expect(song.boxes[0].feel == Feel(swing: 0.6, humanizeTiming: 0.2, humanizeVelocity: 0.3))
    song.setFeel(Feel(swing: .nan, humanizeTiming: 0.4, humanizeVelocity: .nan), boxID: id)
    #expect(song.boxes[0].feel == Feel(swing: 0.6, humanizeTiming: 0.4, humanizeVelocity: 0.3))
    song.setFeel(Feel(swing: 0.9, humanizeTiming: -1, humanizeVelocity: 2), boxID: id)
    #expect(song.boxes[0].feel == Feel(swing: 0.75, humanizeTiming: 0, humanizeVelocity: 1))
    song.setFeel(Feel(swing: 0), boxID: id)
    #expect(song.boxes[0].feel.swing == 0.5)
    #expect(song.validate().isEmpty)
}

@Test func setTintSetsAndClears() {
    var song = makeSong()
    song.setTint(0x3E1C10, boxID: song.id("A"))
    #expect(song.boxes[0].tint == 0x3E1C10)
    song.setTint(nil, boxID: song.id("A"))
    #expect(song.boxes[0].tint == nil)
    #expect(song.validate().isEmpty)
}

// MARK: Chain

@Test func appendChainEntryGoesLast() {
    var song = makeSong("AB")
    song.appendChainEntry(boxID: song.id("A"), repeats: 4)
    song.appendChainEntry(boxID: song.id("B"), repeats: 0)
    song.appendChainEntry(boxID: song.id("B"), repeats: 99)
    #expect(song.chainNames == "ABABB" && song.chain.map(\.repeats) == [1, 1, 4, 1, 16])
    #expect(Set(song.chain.map(\.id)).count == 5)
    #expect(song.validate().isEmpty)
}

@Test func removeChainEntryRemovesOne() {
    var song = makeSong("ABC")
    song.removeChainEntry(at: 1)
    #expect(song.chainNames == "AC" && song.boxNames == "ABC")
    #expect(song.validate().isEmpty)
}

@Test func moveChainEntryReorders() {
    for (from, to, expected) in [(0, 2, "BCA"), (2, 0, "CAB"), (0, 1, "BAC"), (1, 1, "ABC")] {
        var song = makeSong("ABC")
        song.moveChainEntry(from: from, to: to)
        #expect(song.chainNames == expected)
        #expect(song.validate().isEmpty)
    }
}

@Test func setRepeatsClamps() {
    var song = makeSong("ABC")
    song.setRepeats(8, at: 0)
    song.setRepeats(0, at: 1)
    song.setRepeats(17, at: 2)
    #expect(song.chain.map(\.repeats) == [8, 1, 16])
    #expect(song.validate().isEmpty)
}

// MARK: Targets that do not exist

@Test func unknownBoxesChangeNothing() {
    var song = makeSong("AB")
    song.toggleHit(boxID: song.id("A"), ring: 0, step: 0)
    let before = song
    let id = UUID()
    song.toggleHit(boxID: id, ring: 0, step: 0)
    song.setVelocity(0.5, boxID: id, ring: 0, step: 0)
    song.upsertHit(Hit(step: 0), boxID: id, ring: 0)
    song.setStepCount(8, boxID: id, ring: 0)
    song.replaceRing(song.boxes[0].rings[0], boxID: id)
    song.setStyle(.dots, boxID: id, ring: 0)
    song.moveRing(from: 0, to: 1, boxID: id)
    song.renameBox(id, to: "X")
    song.setMeter(Meter(3, 4), boxID: id)
    song.setBPMOverride(90, boxID: id)
    song.setFeel(Feel(swing: 0.6), boxID: id)
    song.setTint(1, boxID: id)
    song.appendChainEntry(boxID: id, repeats: 1)
    let done = [song.addRing(voice: .ride, boxID: id), song.removeRing(at: 0, boxID: id), song.deleteBox(id)]
    let added = song.addBox(duplicating: id)
    #expect(done == [false, false, false] && added == nil)
    #expect(song == before)
}

@Test(arguments: [-1, 3, Int.min, Int.max])
func outOfRangeIndexesChangeNothing(index: Int) {
    var song = makeSong("ABC")
    let id = song.id("A")
    song.toggleHit(boxID: id, ring: 0, step: 0)
    let before = song
    song.toggleHit(boxID: id, ring: index, step: 0)
    song.toggleHit(boxID: id, ring: 0, step: index == 3 ? 16 : index)
    song.setVelocity(0.5, boxID: id, ring: index, step: 0)
    song.upsertHit(Hit(step: 0), boxID: id, ring: index)
    song.setStepCount(8, boxID: id, ring: index)
    song.setStyle(.dots, boxID: id, ring: index)
    song.moveRing(from: index, to: 0, boxID: id)
    song.moveRing(from: 0, to: index, boxID: id)
    song.removeChainEntry(at: index)
    song.moveChainEntry(from: index, to: 0)
    song.moveChainEntry(from: 0, to: index)
    song.setRepeats(5, at: index)
    let removed = song.removeRing(at: index, boxID: id)
    #expect(!removed && song == before)
}
