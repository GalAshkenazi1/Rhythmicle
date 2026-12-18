import Foundation
import Testing
@testable import DrumCore

@Test func kickOnOneAndThreeInSecondBar() {
    var song = Song.blank(name: "T"); song.boxes[0].rings[0].toggle(step: 0); song.boxes[0].rings[0].toggle(step: 8)
    let plan = BarPlan(barIndex: 2, startBeat: 8, boxID: song.boxes[0].id, meter: Meter(4,4), bpm: 120, isCountIn: false)
    var out = ContiguousArray<ScheduledEvent>()
    Scheduler.events(for: plan, in: 8..<12, song: song, into: &out)
    #expect(out.map(\.beat) == [8, 10])
}
@Test func windowIsHalfOpenAndSplitsCleanly() {
    var song = Song.blank(name: "T"); (0..<16).forEach { song.boxes[0].rings[2].toggle(step: $0) }
    song.boxes[0].feel = Feel(swing: 0.6, humanizeTiming: 1, humanizeVelocity: 1)
    let plan = BarPlan(barIndex: 0, startBeat: 0, boxID: song.boxes[0].id, meter: Meter(4,4), bpm: 97, isCountIn: false)
    var whole = ContiguousArray<ScheduledEvent>(); Scheduler.events(for: plan, in: 0..<4, song: song, into: &whole)
    var parts = ContiguousArray<ScheduledEvent>()
    for w in [0.0..<0.37, 0.37..<1.0, 1.0..<2.9, 2.9..<4.0] { Scheduler.events(for: plan, in: w, song: song, into: &parts) }
    #expect(whole.count == 16 && whole == parts)
}
@Test func countInClicksInThreeFour() {
    let song = Song.blank(name: "T")
    let plan = BarPlan(barIndex: -1, startBeat: 0, boxID: song.boxes[0].id, meter: Meter(3,4), bpm: 100, isCountIn: true)
    var out = ContiguousArray<ScheduledEvent>(); Scheduler.events(for: plan, in: 0..<3, song: song, into: &out)
    #expect(out.map(\.beat) == [0, 1, 2]); #expect(out.map(\.gain) == [1, 0.36, 0.36])
    #expect(out.allSatisfy { $0.voice == .click })
}
@Test func missingBoxYieldsNothing() {
    let plan = BarPlan(barIndex: 0, startBeat: 0, boxID: UUID(), meter: Meter(4,4), bpm: 100, isCountIn: false)
    var out = ContiguousArray<ScheduledEvent>(); Scheduler.events(for: plan, in: 0..<4, song: .blank(name: "T"), into: &out)
    #expect(out.isEmpty)
}

// MARK: Beyond the brief

private func events(_ plan: BarPlan, _ window: Range<Double>, _ song: Song) -> ContiguousArray<ScheduledEvent> {
    var out = ContiguousArray<ScheduledEvent>()
    Scheduler.events(for: plan, in: window, song: song, into: &out)
    return out
}

/// One box with the given rings, and a plan for a bar of it.
private func bar(_ rings: [Ring], meter: Meter = Meter(4, 4), feel: Feel = Feel(), barIndex: Int = 0,
                 startBeat: Double = 0, bpm: Double = 120) -> (plan: BarPlan, song: Song) {
    let box = Box(name: "A", meter: meter, rings: rings, feel: feel)
    let song = Song(name: "T", bpm: bpm, boxes: [box], chain: [])
    return (BarPlan(barIndex: barIndex, startBeat: startBeat, boxID: box.id, meter: meter, bpm: bpm, isCountIn: false),
            song)
}

private func full(_ voice: VoiceRole, _ stepCount: Int) -> Ring {
    Ring(voice: voice, stepCount: stepCount, hits: (0..<stepCount).map { Hit(step: $0) })
}

@Test func barPlanLength() {
    let plan = BarPlan(barIndex: 0, startBeat: 8, boxID: UUID(), meter: Meter(7, 8), bpm: 120, isCountIn: false)
    #expect(plan.lengthBeats == 3.5 && plan.endBeat == 11.5)
}

@Test(arguments: [0, 8, 1000.1, 123_456.7])
func everyHitComesOutOnceHoweverTheBarIsCut(startBeat: Double) {
    var random = SeededRandom(seed: 7)
    for barIndex in 0..<40 {
        let (plan, song) = bar([full(.kick, 32), full(.snare, 27), full(.closedHat, 16)], meter: Meter(7, 8),
                               feel: Feel(swing: 0.75, humanizeTiming: 1, humanizeVelocity: 1),
                               barIndex: barIndex, startBeat: startBeat, bpm: 300)
        let whole = events(plan, plan.startBeat..<plan.endBeat, song)
        #expect(whole.count == 75)
        #expect(whole.allSatisfy { $0.beat >= plan.startBeat && $0.beat < plan.endBeat })

        // Random cuts, plus cuts exactly on events, where a closed or open end would double or lose a hit.
        var cuts = [plan.startBeat, plan.endBeat]
        for _ in 0..<20 { cuts.append(plan.startBeat + (random.unit() + 1) / 2 * plan.lengthBeats) }
        cuts += whole.map(\.beat)
        cuts.sort()
        var parts = ContiguousArray<ScheduledEvent>()
        for (from, to) in zip(cuts, cuts.dropFirst()) {
            Scheduler.events(for: plan, in: from..<to, song: song, into: &parts)
        }
        #expect(whole == parts)
    }
}

@Test func humanizedHitsAreClampedIntoTheBar() {
    var early = 0, late = 0
    for barIndex in 0..<50 {
        let (plan, song) = bar([Ring(voice: .kick, stepCount: 16, hits: [Hit(step: 0)]),
                                Ring(voice: .snare, stepCount: 16, hits: [Hit(step: 15, offset: 0.5.nextDown)])],
                               feel: Feel(swing: 0.74, humanizeTiming: 1), barIndex: barIndex, startBeat: 12, bpm: 300)
        let out = events(plan, 12..<16, song)
        #expect(out.map(\.voice) == [.kick, .snare])
        if out.first?.beat == 12 { early += 1 }
        if out.last?.beat == 16.0.nextDown { late += 1 }
    }
    #expect(early > 10 && late > 10)
}

@Test func laterWindowsOfTheBarBoundaryDoNotRepeatAClampedHit() {
    for barIndex in 0..<50 {
        let (plan, song) = bar([Ring(voice: .kick, stepCount: 16, hits: [Hit(step: 0)])],
                               feel: Feel(humanizeTiming: 1), barIndex: barIndex, startBeat: 4, bpm: 300)
        #expect(events(plan, 3..<4, song).isEmpty)
        #expect(events(plan, 3..<9, song).count == 1)
        #expect(events(plan, 8..<9, song).isEmpty)
    }
}

@Test(arguments: [Meter(4, 4), Meter(15, 16), Meter(2, 2)])
func simultaneousEventsAreOrderedByRingThenStep(meter: Meter) {
    // Step 1 pushed late and step 2 pulled early meet 1.5 steps in. The velocity tells them apart.
    let pair = [Hit(step: 1, velocity: 0.1, offset: 0.25), Hit(step: 2, velocity: 0.2, offset: -0.5)]
    let (plan, song) = bar([Ring(voice: .snare, stepCount: 16, hits: pair + [Hit(step: 8)]),
                            Ring(voice: .kick, stepCount: 16, hits: [Hit(step: 0)] + pair)],
                           meter: meter, feel: Feel(swing: 0.625))
    let out = events(plan, 0..<plan.endBeat, song)
    let length = plan.lengthBeats, together = length * 1.5 / 16
    #expect(out.map(\.beat) == [0, together, together, together, together, length / 2])
    #expect(out.map(\.ringIndex) == [1, 0, 0, 1, 1, 0])
    #expect(out.map(\.velocity) == [1, 0.1, 0.2, 0.1, 0.2, 1])
}

@Test func earlierContentsAreLeftAlone() {
    let (plan, song) = bar([full(.kick, 4), full(.snare, 3)])
    let old: ContiguousArray = [
        ScheduledEvent(beat: 99, voice: .ride, gain: 1, velocity: 1, ringIndex: 5),
        ScheduledEvent(beat: 50, voice: .crash, gain: 1, velocity: 1, ringIndex: 4)]
    var out = old
    Scheduler.events(for: plan, in: 0..<4, song: song, into: &out)
    #expect(out.prefix(2) == old[...])
    #expect(Array(out.dropFirst(2)) == Array(events(plan, 0..<4, song)))
    #expect(out.count == 9)
}

@Test func eventCarriesHumanizedVelocityAndItsGain() {
    let feel = Feel(humanizeTiming: 0.5, humanizeVelocity: 1)
    let (plan, song) = bar([full(.kick, 2), Ring(voice: .snare, stepCount: 4, hits: [Hit(step: 1, velocity: 0.6)])],
                           feel: feel, barIndex: 3, startBeat: 12, bpm: 90)
    let expected = Humanizer.apply(to: RingHit(beat: 1, velocity: 0.6, voice: .snare, ringIndex: 1, step: 1),
                                   feel: feel, barIndex: 3, bpm: 90)
    #expect(events(plan, 12..<16, song).filter { $0.voice == .snare } == [
        ScheduledEvent(beat: 12 + expected.beat, voice: .snare, gain: Loudness.gain(velocity: expected.velocity),
                       velocity: expected.velocity, ringIndex: 1, step: 1)])
}

@Test func mutedRingsAreSilent() {
    var (plan, song) = bar([full(.kick, 4), full(.snare, 4)])
    song.boxes[0].rings[0].isMuted = true
    plan.barIndex = 1
    #expect(events(plan, 0..<4, song).map(\.voice) == [.snare, .snare, .snare, .snare])
}

/// The box's meter can be edited while its bar plays. Hits past the planned bar are left out, not piled up at its end.
@Test func hitsBeyondThePlannedBarAreLeftOut() {
    var (plan, song) = bar([full(.kick, 4)], meter: Meter(3, 4))
    song.boxes[0].meter = Meter(4, 4)
    plan.startBeat = 6
    #expect(events(plan, 6..<9, song).map(\.beat) == [6, 7, 8])
}

@Test(arguments: [
    (Meter(7, 8), [3.5, 4, 4.5, 5, 5.5, 6, 6.5]),
    (Meter(15, 16), (0..<15).map { 3.5 + Double($0) / 4 }),
    (Meter(2, 2), [3.5, 5.5]),
])
func countInFollowsTheMeterUnitAndSplitsCleanly(meter: Meter, beats: [Double]) {
    let song = Song.blank(name: "T")
    let plan = BarPlan(barIndex: -2, startBeat: 3.5, boxID: song.boxes[0].id, meter: meter, bpm: 100, isCountIn: true)
    let whole = events(plan, 3.5..<plan.endBeat, song)
    #expect(whole.map(\.beat) == beats)
    #expect(whole.map(\.velocity) == [1] + Array(repeating: 0.6, count: beats.count - 1))
    #expect(events(plan, 3.5..<4.5, song) + events(plan, 4.5..<4.6, song) + events(plan, 4.6..<9, song) == whole)
}

@Test func unplayablePlansYieldNothing() {
    let (good, song) = bar([full(.kick, 4)])
    let everything = -Double.infinity..<Double.infinity
    #expect(events(good, everything, song).count == 4)
    for isCountIn in [false, true] {
        var base = good
        base.isCountIn = isCountIn
        for meter in [Meter(0, 4), Meter(-4, 4), Meter(4, 0), Meter(0, 0), Meter(4, -4)] {
            var plan = base; plan.meter = meter
            #expect(events(plan, everything, song).isEmpty)
        }
        for value in [Double.nan, .infinity, -.infinity] {
            var plan = base; plan.startBeat = value
            #expect(events(plan, everything, song).isEmpty)
            plan = base; plan.bpm = value
            #expect(events(plan, everything, song).isEmpty)
        }
        // So far out that the bar's end rounds to its start: there is no beat inside it.
        var plan = base; plan.startBeat = 1e300
        #expect(events(plan, everything, song).isEmpty)
    }
}

@Test(arguments: [false, true])
func invalidMetersYieldNothing(isCountIn: Bool) {
    let (good, song) = bar([full(.kick, 4)])
    var plan = good
    plan.isCountIn = isCountIn
    for meter in [Meter(33, 4), Meter(1_000_000, 4), Meter(.max, 4), Meter(4, 3), Meter(4, 32), Meter(-4, -4)] {
        plan.meter = meter
        #expect(events(plan, 0..<4, song).isEmpty)
        #expect(events(plan, 100..<104, song).isEmpty)
    }
}

/// Walking this bar's beats up to the window would take years. A regression shows as a test run that never ends.
@Test func anEnormousCountInDoesNotHangForAWindowBeyondTheBar() {
    let (good, song) = bar([full(.kick, 4)])
    var plan = good
    plan.isCountIn = true
    plan.meter = Meter(.max, 4)
    #expect(events(plan, 1e18..<1e19, song).isEmpty)
    #expect(events(plan, 1e19..<2e19, song).isEmpty)
}

@Test(arguments: [Double.nan, .infinity, -.infinity])
func eventsWithoutAFiniteBeatAreDropped(amount: Double) {
    let (plan, song) = bar([full(.kick, 4)], feel: Feel(humanizeTiming: amount))
    #expect(events(plan, -Double.infinity..<Double.infinity, song).isEmpty)
}
