import Foundation
import Testing
@testable import DrumCore

/// Boxes with one kick ring each. Chain entries name their box; an unknown name gives an entry for a missing box.
private func makeSong(boxes: [(String, Meter)], chain: [(String, Int)] = [], bpm: Double = 100,
                      countInBars: Int = 0, trainer: TempoTrainer = TempoTrainer()) -> Song {
    let made = boxes.map { Box(name: $0.0, meter: $0.1, rings: [Ring(voice: .kick, stepCount: 16)]) }
    let entries = chain.map { name, repeats in
        ChainEntry(boxID: made.first { $0.name == name }?.id ?? UUID(), repeats: repeats)
    }
    return Song(name: "T", bpm: bpm, boxes: made, chain: entries, countInBars: countInBars, tempoTrainer: trainer)
}

private func makeSong(_ names: String, chain: [(String, Int)] = [], countInBars: Int = 0,
                      trainer: TempoTrainer = TempoTrainer()) -> Song {
    makeSong(boxes: names.map { (String($0), Meter(4, 4)) }, chain: chain, countInBars: countInBars, trainer: trainer)
}

private func trainer(step: Double = 2, every: Int = 1, target: Double) -> TempoTrainer {
    TempoTrainer(isOn: true, stepBPM: step, everyLoops: every, targetBPM: target)
}

private extension Song {
    func id(_ name: String) -> UUID { boxes.first { $0.name == name }!.id }

    mutating func remove(_ name: String) {
        let id = id(name)
        boxes.removeAll { $0.id == id }
        chain.removeAll { $0.boxID == id }
    }
}

private extension Transport {
    mutating func bars(_ count: Int) -> [BarPlan] { (0..<count).map { _ in nextBar() } }

    /// The names of the next bars' boxes, "?" for a box that is not in `song`.
    mutating func names(_ count: Int, in song: Song) -> String {
        bars(count).map { song.box($0.boxID)?.name ?? "?" }.joined()
    }
}

// MARK: From the brief

@Test func jamLoopsCurrentBox() {
    let song = makeSong("AB")
    var transport = Transport(song: song)
    #expect(transport.mode == .jam && transport.currentBoxID == song.id("A"))
    let plans = transport.bars(3)
    #expect(plans == (0..<3).map {
        BarPlan(barIndex: $0, startBeat: Double($0) * 4, boxID: song.id("A"), meter: Meter(4, 4), bpm: 100,
                isCountIn: false)
    })
}

@Test func queueSwitchesAtBarEnd() {
    let song = makeSong(boxes: [("A", Meter(4, 4)), ("B", Meter(7, 8))])
    var transport = Transport(song: song)
    #expect(transport.nextBar().boxID == song.id("A"))
    transport.queue(boxID: song.id("B"))
    #expect(transport.queuedBoxID == song.id("B"))
    #expect(transport.currentBoxID == song.id("A"))
    let plans = transport.bars(2)
    #expect(plans.map(\.boxID) == [song.id("B"), song.id("B")])
    #expect(plans.map(\.startBeat) == [4, 7.5])
    #expect(plans.map(\.meter) == [Meter(7, 8), Meter(7, 8)])
    #expect(transport.queuedBoxID == nil)
    #expect(transport.currentBoxID == song.id("B"))
}

@Test func queueSameBoxTwiceCancels() {
    let song = makeSong("AB")
    var transport = Transport(song: song)
    _ = transport.nextBar()
    transport.queue(boxID: song.id("B"))
    transport.queue(boxID: song.id("B"))
    #expect(transport.queuedBoxID == nil)
    let plan = transport.nextBar()
    #expect(plan.boxID == song.id("A") && plan.startBeat == 4 && plan.barIndex == 1)
}

@Test func chainOrderLoops() {
    let song = makeSong("AB", chain: [("A", 2), ("B", 1)])
    var transport = Transport(song: song, mode: .chain)
    let plans = transport.bars(7)
    #expect(plans.map(\.boxID) == "AABAABA".map { song.id(String($0)) })
    #expect(plans.map(\.startBeat) == [0, 4, 8, 12, 16, 20, 24])
    #expect(plans.map(\.barIndex) == Array(0..<7))
    #expect(transport.mode == .chain)
}

@Test func queueInChainSwitchesToJam() {
    let song = makeSong("ABC", chain: [("A", 1), ("B", 1)])
    var transport = Transport(song: song, mode: .chain)
    _ = transport.nextBar()
    transport.queue(boxID: song.id("C"))
    #expect(transport.mode == .jam)
    #expect(transport.queuedBoxID == song.id("C"))
    #expect(transport.names(3, in: song) == "CCC")
}

@Test func countInPrecedesFirstBar() {
    let song = makeSong(boxes: [("A", Meter(3, 4))], countInBars: 1)
    var transport = Transport(song: song)
    let plans = transport.bars(2)
    #expect(plans.map(\.isCountIn) == [true, false])
    #expect(plans.map(\.barIndex) == [-1, 0])
    #expect(plans.map(\.startBeat) == [0, 3])
    #expect(plans[0].lengthBeats == 3)
    #expect(plans.map(\.boxID) == [song.id("A"), song.id("A")])
    #expect(plans.map(\.bpm) == [100, 100])
}

@Test func trainerInJam() {
    var transport = Transport(song: makeSong("A", trainer: trainer(every: 2, target: 104)))
    #expect(transport.bars(7).map(\.bpm) == [100, 100, 102, 102, 104, 104, 104])
    #expect(transport.trainerIncrease == 4)
}

@Test func trainerInChainCountsPasses() {
    let song = makeSong("AB", chain: [("A", 1), ("B", 1)], trainer: trainer(target: 110))
    var transport = Transport(song: song, mode: .chain)
    let plans = transport.bars(4)
    #expect(plans.map(\.bpm) == [100, 100, 102, 102])
    #expect(plans.map(\.boxID) == "ABAB".map { song.id(String($0)) })
}

@Test func bpmOverridePlusTrainer() {
    var song = makeSong("AB", trainer: trainer(target: 102))
    song.boxes[1].bpmOverride = 140
    var transport = Transport(song: song)
    _ = transport.nextBar()
    transport.queue(boxID: song.id("B"))
    #expect(transport.nextBar().bpm == 142)
    #expect(transport.trainerIncrease == 2)
}

@Test func trainerTargetBelowBPMNeverIncreases() {
    var transport = Transport(song: makeSong("A", trainer: trainer(target: 90)))
    #expect(transport.bars(5).map(\.bpm) == [100, 100, 100, 100, 100])
    #expect(transport.trainerIncrease == 0)
}

/// The chain entries may still be there: the transport has to skip them by itself.
@Test(arguments: [false, true]) func updateDropsDeletedBoxes(keepsEntries: Bool) {
    var song = makeSong("ABC", chain: [("C", 1), ("A", 1), ("B", 2)])
    var transport = Transport(song: song, startBoxID: song.id("B"))
    #expect(transport.nextBar().boxID == song.id("B"))
    transport.queue(boxID: song.id("C"))
    let chain = song.chain
    song.remove("B")
    song.remove("C")
    if keepsEntries { song.chain = chain }
    transport.update(song: song)
    #expect(transport.queuedBoxID == nil)
    let plan = transport.nextBar()
    #expect(plan == BarPlan(barIndex: 1, startBeat: 4, boxID: song.id("A"), meter: Meter(4, 4), bpm: 100,
                            isCountIn: false))
    #expect(transport.currentBoxID == song.id("A"))
    transport.setMode(.chain)
    #expect(transport.names(3, in: song) == "AAA")
}

// MARK: Starting

@Test func startBoxIsUsedAndAnUnknownOneFallsBackToTheFirst() {
    let song = makeSong("AB")
    var known = Transport(song: song, startBoxID: song.id("B"))
    #expect(known.currentBoxID == song.id("B"))
    #expect(known.names(2, in: song) == "BB")
    var unknown = Transport(song: song, startBoxID: UUID())
    #expect(unknown.currentBoxID == song.id("A"))
    #expect(unknown.names(2, in: song) == "AA")
}

@Test func chainStartsAtTheFirstPlayableEntryOrTheStartBoxsEntry() {
    let song = makeSong("ABC", chain: [("gone", 2), ("B", 1), ("A", 2)])
    var plain = Transport(song: song, mode: .chain)
    #expect(plain.currentBoxID == song.id("B"))
    #expect(plain.names(4, in: song) == "BAAB")
    var fromA = Transport(song: song, mode: .chain, startBoxID: song.id("A"))
    #expect(fromA.currentBoxID == song.id("A"))
    #expect(fromA.names(4, in: song) == "AABA")
    // C has no entry, so the chain plays from its start.
    var fromC = Transport(song: song, mode: .chain, startBoxID: song.id("C"))
    #expect(fromC.currentBoxID == song.id("B"))
    #expect(fromC.names(2, in: song) == "BA")
}

@Test func countInUsesMeterAndTempoOfTheFirstBoxThatWillPlay() {
    var song = makeSong(boxes: [("A", Meter(4, 4)), ("B", Meter(5, 8))], chain: [("gone", 1), ("B", 1), ("A", 1)],
                        countInBars: 2, trainer: trainer(target: 200))
    song.boxes[1].bpmOverride = 140
    var transport = Transport(song: song, mode: .chain)
    let plans = transport.bars(4)
    #expect(plans.map(\.isCountIn) == [true, true, false, false])
    #expect(plans.map(\.barIndex) == [-2, -1, 0, 1])
    #expect(plans.map(\.startBeat) == [0, 2.5, 5, 7.5])
    #expect(plans.map(\.meter) == [Meter(5, 8), Meter(5, 8), Meter(5, 8), Meter(4, 4)])
    #expect(plans.map(\.boxID) == "BBBA".map { song.id(String($0)) })
    #expect(plans.map(\.bpm) == [140, 140, 140, 100])
}

@Test func countInFollowsAQueueOrModeChange() {
    let song = makeSong(boxes: [("A", Meter(4, 4)), ("B", Meter(3, 4))], chain: [("B", 1), ("A", 1)], countInBars: 2)
    var queued = Transport(song: song)
    #expect(queued.nextBar().meter == Meter(4, 4))
    queued.queue(boxID: song.id("B"))
    let click = queued.nextBar()
    #expect(click.isCountIn && click.meter == Meter(3, 4))
    #expect(queued.queuedBoxID == song.id("B"))
    let first = queued.nextBar()
    #expect(first.boxID == song.id("B") && first.barIndex == 0 && first.startBeat == 7)
    #expect(queued.queuedBoxID == nil)

    var cancelled = Transport(song: song)
    cancelled.queue(boxID: song.id("B"))
    _ = cancelled.nextBar()
    cancelled.queue(boxID: song.id("B"))
    #expect(cancelled.names(2, in: song) == "AA")

    var chained = Transport(song: song)
    _ = chained.nextBar()
    chained.setMode(.chain)
    #expect(chained.names(3, in: song) == "BBA")
}

@Test func countInCanBeLeftOutAndIsLimitedToTwoBars() {
    var without = Transport(song: makeSong("A", countInBars: 2), includeCountIn: false)
    #expect(without.nextBar().barIndex == 0)
    var many = Transport(song: makeSong("A", countInBars: .max))
    #expect(many.bars(3).map(\.barIndex) == [-2, -1, 0])
    var negative = Transport(song: makeSong("A", countInBars: .min))
    #expect(negative.nextBar().barIndex == 0)
}

// MARK: Queue and mode

@Test func queueingAnUnknownBoxDoesNothing() {
    let song = makeSong("AB", chain: [("A", 1), ("B", 1)])
    var chain = Transport(song: song, mode: .chain)
    chain.queue(boxID: UUID())
    #expect(chain.mode == .chain && chain.queuedBoxID == nil)
    #expect(chain.names(3, in: song) == "ABA")
    var jam = Transport(song: song)
    jam.queue(boxID: song.id("B"))
    jam.queue(boxID: UUID())
    #expect(jam.queuedBoxID == song.id("B"))
}

@Test func queueingAnotherBoxReplacesTheFirst() {
    let song = makeSong("ABC")
    var transport = Transport(song: song)
    _ = transport.nextBar()
    transport.queue(boxID: song.id("B"))
    transport.queue(boxID: song.id("C"))
    #expect(transport.names(2, in: song) == "CC")
}

@Test func settingChainModeRestartsTheChainAndDropsTheQueue() {
    let song = makeSong("ABC", chain: [("A", 2), ("B", 1)])
    var transport = Transport(song: song, startBoxID: song.id("C"))
    _ = transport.nextBar()
    transport.queue(boxID: song.id("B"))
    transport.setMode(.chain)
    #expect(transport.mode == .chain && transport.queuedBoxID == nil)
    #expect(transport.currentBoxID == song.id("C"))
    #expect(transport.names(4, in: song) == "AABA")
    transport.setMode(.chain)
    #expect(transport.names(3, in: song) == "AAB")
}

@Test func settingJamModeLoopsThePlayingBox() {
    let song = makeSong("AB", chain: [("A", 1), ("B", 1)])
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.names(2, in: song) == "AB")
    transport.setMode(.jam)
    #expect(transport.names(2, in: song) == "BB")
    transport.setMode(.chain)
    #expect(transport.names(3, in: song) == "ABA")
}

@Test(arguments: [0, -3, Int.min]) func repeatsBelowOneCountAsOne(repeats: Int) {
    let song = makeSong("AB", chain: [("A", repeats), ("B", 1)])
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.names(3, in: song) == "ABA")
}

@Test func chainWithoutPlayableEntriesLoopsTheCurrentBox() {
    for chain in [[], [("gone", 1), ("gone too", 2)]] {
        var song = makeSong("AB", chain: chain, trainer: trainer(target: 200))
        var transport = Transport(song: song, mode: .chain, startBoxID: song.id("B"))
        #expect(transport.mode == .chain && transport.currentBoxID == song.id("B"))
        let plans = transport.bars(3)
        #expect(plans.map(\.boxID) == Array(repeating: song.id("B"), count: 3))
        // Each bar is then a loop, as in jam mode.
        #expect(plans.map(\.bpm) == [100, 102, 104])
        song.chain = [ChainEntry(boxID: song.id("A"), repeats: 1), ChainEntry(boxID: song.id("B"), repeats: 1)]
        transport.update(song: song)
        #expect(transport.names(3, in: song) == "ABA")
    }
}

// MARK: Editing while playing

@Test func chainPositionFollowsTheEntryThroughEdits() {
    var song = makeSong("ABCD", chain: [("A", 1), ("B", 3), ("C", 1)])
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.names(2, in: song) == "AB")
    let (a, b, c) = (song.chain[0], song.chain[1], song.chain[2])
    let d = ChainEntry(boxID: song.id("D"), repeats: 1)

    song.chain = [d, c, a, b]   // inserted and reordered: B has two repeats left, then wraps to D
    transport.update(song: song)
    #expect(transport.names(3, in: song) == "BBD")
    song.chain = [b, d, a]      // an entry after it deleted, others moved
    transport.update(song: song)
    #expect(transport.names(2, in: song) == "AB")
    song.chain = [b, a]         // an entry after the next one deleted
    transport.update(song: song)
    #expect(transport.names(3, in: song) == "BBA")
}

@Test func fewerRepeatsThanAlreadyPlayedMovesOn() {
    var song = makeSong("AB", chain: [("A", 4), ("B", 1)])
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.names(3, in: song) == "AAA")
    song.chain[0].repeats = 2
    transport.update(song: song)
    #expect(transport.names(3, in: song) == "BAA")
}

@Test func deletedCurrentEntryContinuesWithTheOneNowAtItsIndex() {
    var song = makeSong("ABC", chain: [("A", 1), ("B", 2), ("C", 2)])
    var middle = Transport(song: song, mode: .chain)
    #expect(middle.names(2, in: song) == "AB")
    var last = middle
    #expect(last.names(2, in: song) == "BC")
    let full = song

    song.chain.remove(at: 1)
    middle.update(song: song)
    #expect(middle.names(4, in: song) == "CCAC")

    song = full
    song.chain.remove(at: 2)
    last.update(song: song)
    #expect(last.names(3, in: song) == "ABB")
}

/// In chain mode a deleted box takes its entries along, and the chain carries on from there.
@Test(arguments: [false, true]) func deletingThePlayingBoxInAChain(keepsEntries: Bool) {
    var song = makeSong("ABCD", chain: [("A", 1), ("B", 2), ("C", 1), ("D", 1)])
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.names(2, in: song) == "AB")
    // Deleting the entry before it as well must not shift the place.
    for name in ["A", "B"] {
        let chain = song.chain
        song.remove(name)
        if keepsEntries { song.chain = chain }
        transport.update(song: song)
    }
    #expect(transport.names(3, in: song) == "CDC")
}

@Test func missingEntriesDoNotCountTowardsTheIndex() {
    var song = makeSong("ABCD", chain: [("gone", 1), ("A", 1), ("B", 1), ("C", 1), ("D", 1)])
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.names(2, in: song) == "AB")
    song.chain.remove(at: 0)
    song.chain.remove(at: 1)
    transport.update(song: song)
    #expect(transport.names(3, in: song) == "CDA")
}

@Test func anEntryPutBackBeforeTheBarLineKeepsItsPlace() {
    let song = makeSong("ABC", chain: [("A", 1), ("B", 2), ("C", 1)])
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.names(2, in: song) == "AB")
    var edited = song
    edited.remove("B")
    transport.update(song: edited)
    transport.update(song: song)
    #expect(transport.names(3, in: song) == "BCA")
}

@Test func entriesSharingAnIDStillPlayInOrder() {
    var song = makeSong("ABC", chain: [("A", 1), ("B", 1), ("C", 1)])
    song.chain[1].id = song.chain[0].id
    song.chain[2].id = song.chain[0].id
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.names(4, in: song) == "ABCA")
}

@Test func editsToMeterAndTempoApplyAtTheNextBar() {
    var song = makeSong("A")
    var transport = Transport(song: song)
    _ = transport.nextBar()
    song.bpm = 130
    song.boxes[0].meter = Meter(3, 4)
    transport.update(song: song)
    let plans = transport.bars(2)
    #expect(plans.map(\.bpm) == [130, 130])
    #expect(plans.map(\.startBeat) == [4, 7])
    #expect(plans.map(\.meter) == [Meter(3, 4), Meter(3, 4)])
}

@Test func songWithoutBoxesKeepsTheBarsComing() {
    var song = makeSong("A", chain: [("A", 1)])
    let full = song
    let id = song.id("A")
    song.boxes = []
    for mode in [PlayMode.jam, .chain] {
        var transport = Transport(song: full, mode: mode)
        _ = transport.nextBar()
        transport.update(song: song)
        let plans = transport.bars(2)
        #expect(plans.map(\.boxID) == [id, id])
        #expect(plans.map(\.meter) == [Meter(4, 4), Meter(4, 4)])
        #expect(plans.map(\.startBeat) == [4, 8])
        #expect(plans.map(\.bpm) == [100, 100])
        var out = ContiguousArray<ScheduledEvent>()
        Scheduler.events(for: plans[0], in: 0..<100, song: song, into: &out)
        #expect(out.isEmpty)

        var empty = Transport(song: song, mode: mode, startBoxID: UUID())
        #expect(empty.bars(2).map(\.boxID) == [empty.currentBoxID, empty.currentBoxID])
    }
}

/// A bar without a positive, finite length would stop the beat line or poison it for the rest of the session.
@Test(arguments: [Meter(0, 4), Meter(4, 0), Meter(0, 0), Meter(.max, 4), Meter(-4, 4)])
func unsupportedMetersArePlannedAsFourFour(meter: Meter) {
    var transport = Transport(song: makeSong(boxes: [("A", meter)], countInBars: 1))
    let plans = transport.bars(3)
    #expect(plans.map(\.startBeat) == [0, 4, 8])
    #expect(plans.allSatisfy { $0.meter == Meter(4, 4) })
}

/// Such a box still gets a bar, so that playback carries on, but its hits have no places in it.
@Test(arguments: [Meter(0, 4), Meter(-4, 4), Meter(4, 0), Meter(4, 3)])
func aBoxWithAnUnsupportedMeterIsSilent(meter: Meter) {
    var song = makeSong(boxes: [("A", meter), ("B", Meter(4, 4))], chain: [("A", 1), ("B", 1)], countInBars: 1)
    for index in song.boxes.indices {
        song.boxes[index].rings = [Ring(voice: .kick, stepCount: 4, hits: (0..<4).map { Hit(step: $0) })]
    }
    var transport = Transport(song: song, mode: .chain)
    let beats = transport.bars(3).map { plan in
        var out = ContiguousArray<ScheduledEvent>()
        Scheduler.events(for: plan, in: plan.startBeat..<plan.endBeat, song: song, into: &out)
        return out.map(\.beat)
    }
    #expect(beats == [[0, 1, 2, 3], [], [8, 9, 10, 11]])
}

// MARK: Tempo limits

@Test(arguments: [(0, 30), (-10, 30), (29.9, 30), (300.1, 300), (1e300, 300), (.nan, 100), (.infinity, 100),
                  (-.infinity, 100)] as [(Double, Double)])
func temposOutsideTheRangeArePlannedInsideIt(bpm: Double, expected: Double) {
    var song = makeSong(boxes: [("A", Meter(4, 4))], bpm: bpm, countInBars: 1)
    var fromSong = Transport(song: song)
    #expect(fromSong.bars(3).map(\.bpm) == [expected, expected, expected])

    song.bpm = 120
    song.boxes[0].bpmOverride = bpm
    var fromOverride = Transport(song: song)
    #expect(fromOverride.bars(3).map(\.bpm) == [expected, expected, expected])
}

@Test func overridePlusTrainerStopsAtTheFastestTempo() {
    var song = makeSong("A", trainer: trainer(step: 10, target: 200))
    song.boxes[0].bpmOverride = 285
    var transport = Transport(song: song)
    #expect(transport.bars(4).map(\.bpm) == [285, 295, 300, 300])
    #expect(transport.trainerIncrease == 30)
}

// MARK: Tempo trainer

@Test func trainerShortensTheLastStepToLandOnTheTarget() {
    var transport = Transport(song: makeSong("A", trainer: trainer(step: 3, target: 110)))
    #expect(transport.bars(7).map(\.bpm) == [100, 103, 106, 109, 110, 110, 110])
    #expect(transport.trainerIncrease == 10)
}

/// Fractions that have no exact Double must not leave the tempo a hair beside the target.
@Test func trainerLandsOnFractionalTargets() {
    for tenth in 1..<10 {
        let target = 110 + Double(tenth) / 10
        let song = makeSong(boxes: [("A", Meter(4, 4))], bpm: 100.1, trainer: trainer(step: 2.7, target: target))
        var transport = Transport(song: song)
        let tempos = transport.bars(8).map(\.bpm)
        #expect(tempos.allSatisfy { $0 <= target } && tempos.last == target, "\(target): \(tempos)")
    }

    // One step reaches the target, so the third bar has to be on it and stay there.
    var song = makeSong("A", trainer: trainer(step: 300, target: 0))
    func landsExactly(from bpm: Double, on target: Double) -> Bool {
        song.bpm = bpm
        song.tempoTrainer.targetBPM = target
        var transport = Transport(song: song)
        return transport.nextBar().bpm == bpm && transport.nextBar().bpm == target && transport.nextBar().bpm == target
    }
    #expect(landsExactly(from: 39.9, on: 121.3))
    var misses: [String] = []
    for (unit, bpmStride, targetStride) in [(10.0, 7, 11), (100.0, 97, 89)] {
        for bpm in stride(from: Int(30 * unit), to: Int(300 * unit), by: bpmStride) {
            for target in stride(from: bpm + 1, through: Int(300 * unit), by: targetStride)
            where !landsExactly(from: Double(bpm) / unit, on: Double(target) / unit) {
                misses.append("\(Double(bpm) / unit) to \(Double(target) / unit)")
            }
        }
    }
    #expect(misses.isEmpty, "\(misses.count) misses, such as \(misses.prefix(5))")
}

@Test(arguments: [Double.nan, .infinity, -.infinity]) func trainerIgnoresASongWithoutAUsableTempo(bpm: Double) {
    var song = makeSong("A", trainer: trainer(step: 10, target: 120))
    song.bpm = bpm
    song.boxes[0].bpmOverride = 100
    var transport = Transport(song: song)
    #expect(transport.bars(5).map(\.bpm) == [100, 100, 100, 100, 100])
    #expect(transport.trainerIncrease == 0)
}

@Test func trainerNeverSlowsDownWhenTheSongPassesTheTarget() {
    var song = makeSong("A", trainer: trainer(target: 104))
    var transport = Transport(song: song)
    #expect(transport.bars(3).map(\.bpm) == [100, 102, 104])
    song.bpm = 103
    transport.update(song: song)
    #expect(transport.bars(2).map(\.bpm) == [107, 107])
}

@Test func countInBarsAreNotLoops() {
    var transport = Transport(song: makeSong("A", countInBars: 2, trainer: trainer(every: 2, target: 200)))
    #expect(transport.bars(7).map(\.bpm) == [100, 100, 100, 100, 102, 102, 104])
}

/// For showing it: the song may have been edited since the bar was planned.
@Test func eachBarSaysHowMuchTheTrainerHasAdded() {
    var song = makeSong("A", countInBars: 1, trainer: trainer(step: 10, target: 125))
    var transport = Transport(song: song)
    #expect((0..<5).map { _ in transport.nextBar().trainerIncrease } == [0, 0, 10, 20, 25])
    song.bpm = 290
    transport.update(song: song)
    let bar = transport.nextBar()
    #expect(bar.bpm == 300 && bar.trainerIncrease == 25, "Also when the fastest tempo leaves no room for it")
}

@Test func trainerTurnedOffKeepsTheIncrease() {
    var song = makeSong("A", trainer: trainer(every: 2, target: 200))
    var transport = Transport(song: song)
    #expect(transport.bars(4).map(\.bpm) == [100, 100, 102, 102])
    song.tempoTrainer.isOn = false
    transport.update(song: song)
    #expect(transport.bars(3).map(\.bpm) == [102, 102, 102])
    #expect(transport.trainerIncrease == 2)
    song.tempoTrainer.isOn = true
    transport.update(song: song)
    #expect(transport.bars(3).map(\.bpm) == [102, 104, 104])
}

@Test func trainerCountsOnlyWholeChainPasses() {
    let song = makeSong("AB", chain: [("A", 2), ("B", 1)], trainer: trainer(target: 200))
    var repeats = Transport(song: song, mode: .chain)
    #expect(repeats.bars(7).map(\.bpm) == [100, 100, 100, 102, 102, 102, 104])

    var fromB = Transport(song: song, mode: .chain, startBoxID: song.id("B"))
    #expect(fromB.bars(5).map(\.bpm) == [100, 100, 100, 100, 102])

    var restarted = Transport(song: song, mode: .chain)
    _ = restarted.bars(2)
    restarted.setMode(.chain)
    #expect(restarted.bars(4).map(\.bpm) == [100, 100, 100, 102])
}

@Test func theLoopEndingAtAModeChangeCounts() {
    let song = makeSong("AB", chain: [("A", 1), ("B", 1)], trainer: trainer(target: 200))
    var wholePass = Transport(song: song, mode: .chain)
    _ = wholePass.bars(2)
    wholePass.queue(boxID: song.id("A"))
    #expect(wholePass.nextBar().bpm == 102)

    var halfPass = Transport(song: song, mode: .chain)
    _ = halfPass.nextBar()
    halfPass.queue(boxID: song.id("A"))
    #expect(halfPass.bars(2).map(\.bpm) == [100, 102])

    var fromJam = Transport(song: song)
    _ = fromJam.nextBar()
    fromJam.setMode(.chain)
    #expect(fromJam.bars(3).map(\.bpm) == [102, 102, 104])
}

@Test func absurdTrainerValuesAreHarmless() {
    for every in [0, -1, Int.min] {
        var transport = Transport(song: makeSong("A", trainer: trainer(every: every, target: 104)))
        #expect(transport.bars(4).map(\.bpm) == [100, 102, 104, 104])
    }
    var never = Transport(song: makeSong("A", trainer: trainer(every: .max, target: 200)))
    #expect(never.bars(3).map(\.bpm) == [100, 100, 100])
    for value in [Double.nan, .infinity, -.infinity] {
        for settings in [trainer(step: value, target: 200), trainer(target: value)] {
            var transport = Transport(song: makeSong("A", trainer: settings))
            #expect(transport.bars(3).map(\.bpm) == [100, 100, 100])
        }
    }
    for step in [0.0, -5] {
        var transport = Transport(song: makeSong("A", trainer: trainer(step: step, target: 200)))
        #expect(transport.bars(3).map(\.bpm) == [100, 100, 100])
    }
}

// MARK: Chain progress

private extension BarPlan {
    /// The entry's place in the chain and "bar x of y", for example "1:2/3". "-" if the bar is not from the chain.
    func progress(in song: Song) -> String {
        guard let id = chainEntryID else { return repeatIndex == 0 && repeatCount == 1 ? "-" : "wrong" }
        let place = song.chain.firstIndex { $0.id == id }.map(String.init) ?? "?"
        return "\(place):\(repeatIndex + 1)/\(repeatCount)"
    }
}

@Test func chainBarsSayWhichEntryAndRepeatTheyAre() {
    let song = makeSong("AB", chain: [("A", 3), ("gone", 2), ("B", 1), ("A", 2)], countInBars: 1)
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.bars(8).map { $0.progress(in: song) }
        == ["-", "0:1/3", "0:2/3", "0:3/3", "2:1/1", "3:1/2", "3:2/2", "0:1/3"])
}

@Test func jamBarsHaveNoChainProgress() {
    let song = makeSong("AB", chain: [("A", 3), ("B", 2)])
    var transport = Transport(song: song)
    #expect(transport.bars(2).map { $0.progress(in: song) } == ["-", "-"])
    transport.setMode(.chain)
    #expect(transport.bars(2).map { $0.progress(in: song) } == ["0:1/3", "0:2/3"])
    transport.queue(boxID: song.id("B"))
    #expect(transport.bars(2).map { $0.progress(in: song) } == ["-", "-"])

    let unchained = makeSong("A")
    var empty = Transport(song: unchained, mode: .chain)
    #expect(empty.nextBar().progress(in: unchained) == "-")
}

@Test func chainProgressFollowsEdits() {
    var song = makeSong("AB", chain: [("A", 4), ("B", 1)])
    var transport = Transport(song: song, mode: .chain)
    #expect(transport.bars(2).map { $0.progress(in: song) } == ["0:1/4", "0:2/4"])
    song.chain.reverse()
    song.chain[1].repeats = 3
    transport.update(song: song)
    #expect(transport.bars(2).map { $0.progress(in: song) } == ["1:3/3", "0:1/1"])
    song.chain[1].repeats = 0
    transport.update(song: song)
    #expect(transport.nextBar().progress(in: song) == "1:1/1")
}
