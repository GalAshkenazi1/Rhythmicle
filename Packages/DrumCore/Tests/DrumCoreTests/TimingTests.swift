import Foundation
import Testing
@testable import DrumCore

@Test func straightSixteenths() {
    #expect(Timing.position(of: Hit(step: 4), stepCount: 16, barLength: 4, swing: 0.5) == 1.0)
}
@Test func swingDelaysOddSteps() {
    let p = Timing.position(of: Hit(step: 1), stepCount: 16, barLength: 4, swing: 2.0/3.0)
    #expect(abs(p - (0.25 + 0.25/3)) < 1e-9)
    #expect(Timing.position(of: Hit(step: 2), stepCount: 16, barLength: 4, swing: 2.0/3.0) == 0.5)
}
@Test func swingIgnoredOnOddStepCounts() {
    #expect(abs(Timing.position(of: Hit(step: 1), stepCount: 5, barLength: 4, swing: 0.75) - 0.8) < 1e-9)
}
@Test func sevenEight() {
    #expect(Timing.position(of: Hit(step: 7), stepCount: 14, barLength: 3.5, swing: 0.5) == 1.75)
}
@Test func negativeOffsetWrapsToBarEnd() {
    let p = Timing.position(of: Hit(step: 0, offset: -0.25), stepCount: 16, barLength: 4, swing: 0.5)
    #expect(abs(p - 3.9375) < 1e-9)
}
@Test func polyrhythmThreeAgainstFour() {
    let box = Box(id: UUID(), name: "A", meter: Meter(4, 4), bpmOverride: nil, rings: [
        Ring(voice: .cowbell, stepCount: 3, hits: (0..<3).map { Hit(step: $0) }),
        Ring(voice: .clave, stepCount: 4, hits: (0..<4).map { Hit(step: $0) })], feel: Feel())
    let beats = box.ringHits().map(\.beat)
    #expect(beats.count == 7)
    #expect(beats.contains { abs($0 - 4.0/3.0) < 1e-9 } && beats.contains(3.0))
}
@Test func soloAndMute() {
    var box = Song.blank(name: "T").boxes[0]
    box.rings[0].toggle(step: 0); box.rings[1].toggle(step: 4); box.rings[2].toggle(step: 2)
    box.rings[1].isSoloed = true
    #expect(box.ringHits().map(\.voice) == [.snare])
    box.rings[1].isSoloed = false; box.rings[1].isMuted = true
    #expect(Set(box.ringHits().map(\.voice)) == [.kick, .closedHat])
}

// MARK: Beyond the brief

/// Adding a bar to a tiny negative position rounds to exactly the bar length, which belongs to the next bar.
@Test(arguments: [1e-17, 1e-300, Double.leastNonzeroMagnitude])
func tinyNegativeOffsetStaysInsideTheBar(size: Double) {
    for barLength in [0.25, 3.5, 4, 64] {
        let p = Timing.position(of: Hit(step: 0, offset: -size), stepCount: 16, barLength: barLength, swing: 0.5)
        #expect(p == 0)
    }
}
@Test func everyPositionIsInsideTheBar() {
    for meter in [Meter(1, 16), Meter(7, 8), Meter(4, 4), Meter(32, 2)] {
        let barLength = meter.quarterNotesPerBar
        for stepCount in 2...32 {
            for step in 0..<stepCount {
                for offset in [-0.5, -1e-17, 0, 0.5.nextDown] {
                    for swing in [0.5, 2.0/3.0, 0.75] {
                        let p = Timing.position(of: Hit(step: step, offset: offset), stepCount: stepCount,
                                                barLength: barLength, swing: swing)
                        #expect((0..<barLength).contains(p))
                    }
                }
            }
        }
    }
}
@Test func simultaneousHitsAreOrderedByRingThenStep() {
    // Step 1 pushed late and step 2 pulled early meet at 1.5 steps, which is 0.375 beats.
    let pair = [Hit(step: 1, offset: 0.25), Hit(step: 2, offset: -0.5)]
    let box = Box(name: "A", meter: Meter(4, 4), rings: [
        Ring(voice: .snare, stepCount: 16, hits: pair),
        Ring(voice: .kick, stepCount: 16, hits: pair)], feel: Feel(swing: 0.625))
    let hits = box.ringHits()
    #expect(hits.map(\.beat) == [0.375, 0.375, 0.375, 0.375])
    #expect(hits.map(\.ringIndex) == [0, 0, 1, 1])
    #expect(hits.map(\.step) == [1, 2, 1, 2])
}
@Test func ringHitsCarryVelocityAndUseTheBoxSwing() {
    let box = Box(name: "A", meter: Meter(4, 4), rings: [
        Ring(voice: .closedHat, stepCount: 8, hits: [Hit(step: 1, velocity: 0.4)])], feel: Feel(swing: 0.75))
    #expect(box.ringHits() == [RingHit(beat: 0.75, velocity: 0.4, voice: .closedHat, ringIndex: 0, step: 1)])
}
@Test func mutedRingIsSilentEvenWhenSoloed() {
    var box = Song.blank(name: "T").boxes[0]
    box.rings[0].toggle(step: 0); box.rings[1].toggle(step: 4)
    box.rings[1].isSoloed = true; box.rings[1].isMuted = true
    #expect(box.ringHits().isEmpty)
}
@Test func visitorGoesInRingThenStepOrder() {
    let box = Box(name: "A", meter: Meter(4, 4), rings: [
        Ring(voice: .kick, stepCount: 4, hits: [Hit(step: 0), Hit(step: 3)]),
        Ring(voice: .snare, stepCount: 4, hits: [Hit(step: 1)])])
    var visited: [RingHit] = []
    box.forEachAudibleHit { visited.append($0) }
    #expect(visited.map(\.ringIndex) == [0, 0, 1])
    #expect(visited.map(\.step) == [0, 3, 1])
    #expect(box.ringHits().map(\.step) == [0, 1, 3])
}
/// Rings with different step counts that meet must land on exactly the same beat, or the two drums flam.
@Test(arguments: [Meter(4, 4), Meter(7, 8), Meter(3, 4)])
func coincidentStepsHaveEqualPositions(meter: Meter) {
    func position(_ step: Int, _ stepCount: Int) -> Double {
        Timing.position(of: Hit(step: step), stepCount: stepCount, barLength: meter.quarterNotesPerBar, swing: 0.5)
    }
    for n in 2...32 {
        for m in 2...32 {
            for i in 0..<n where (i * m).isMultiple(of: n) {
                let j = i * m / n
                #expect(position(i, n) == position(j, m), "step \(i) of \(n) and step \(j) of \(m)")
            }
        }
    }
}
@Test(arguments: [-4.0, -0.0, 0, -Double.infinity, Double.nan])
func barWithoutLengthPutsEverythingOnTheDownbeat(barLength: Double) {
    for step in 0..<4 {
        let hit = Hit(step: step, offset: 0.25)
        #expect(Timing.position(of: hit, stepCount: 4, barLength: barLength, swing: 0.6) == 0)
    }
}
