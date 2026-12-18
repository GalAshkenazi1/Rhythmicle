import Foundation
import Testing
@testable import DrumCore

@Test func toggleAddsSortedAndRemoves() {
    var r = Ring(voice: .kick, stepCount: 16)
    r.toggle(step: 8); r.toggle(step: 0)
    #expect(r.hits.map(\.step) == [0, 8])
    r.toggle(step: 8)
    #expect(r.hits.map(\.step) == [0])
}

@Test func remap16To12() {
    var r = Ring(voice: .kick, stepCount: 16, hits: [0, 4, 8, 12].map { Hit(step: $0) })
    r.setStepCount(12)
    #expect(r.hits.map(\.step) == [0, 3, 6, 9])
}

@Test func remapCollisionKeepsLouderAndClearsOffset() {
    var r = Ring(voice: .snare, stepCount: 16,
                 hits: [Hit(step: 0, velocity: 0.4, offset: 0.2), Hit(step: 1, velocity: 1.0)])
    r.setStepCount(4)
    #expect(r.hits == [Hit(step: 0, velocity: 1.0, offset: 0)])
}

@Test func stepCountIsClamped() {
    var r = Ring(voice: .rim, stepCount: 16)
    r.setStepCount(40); #expect(r.stepCount == 32)
    r.setStepCount(1);  #expect(r.stepCount == 2)
}

@Test func velocityIsClamped() {
    var r = Ring(voice: .rim, stepCount: 8, hits: [Hit(step: 2)])
    r.setVelocity(0.0, step: 2); #expect(r.hit(at: 2)?.velocity == 0.05)
    r.setVelocity(3.0, step: 2); #expect(r.hit(at: 2)?.velocity == 1.0)
    r.setVelocity(0.5, step: 3); #expect(r.hit(at: 3) == nil)   // no-op on empty step
}

@Test func ringStyleDefaultsByVoice() {
    #expect(Ring(voice: .closedHat, stepCount: 16).style == .dots)
    #expect(Ring(voice: .kick, stepCount: 16).style == .shape)
    #expect(Ring(voice: .ride, stepCount: 8, style: .shape).style == .shape)
}

@Test func ringInitNormalisesHits() {
    let r = Ring(voice: .kick, stepCount: 8, hits: [
        Hit(step: 5, velocity: 9, offset: 2), Hit(step: 1, velocity: 0.3), Hit(step: 1, velocity: 0.7),
        Hit(step: 1, velocity: 0.5), Hit(step: 8), Hit(step: -1), Hit(step: 0, velocity: 0, offset: -2),
    ])
    #expect(r.hits == [
        Hit(step: 0, velocity: 0.05, offset: -0.5), Hit(step: 1, velocity: 0.7),
        Hit(step: 5, velocity: 1, offset: 0.5.nextDown),
    ])
    #expect(Ring(voice: .kick, stepCount: 0).stepCount == 2)
    #expect(Ring(voice: .kick, stepCount: .max).stepCount == 32)
}

@Test func nonFiniteHitValuesBecomeDefaults() {
    let r = Ring(voice: .kick, stepCount: 4, hits: [Hit(step: 0, velocity: .nan, offset: .nan)])
    #expect(r.hits == [Hit(step: 0)])
}

@Test func outOfRangeStepsAreIgnored() {
    var r = Ring(voice: .kick, stepCount: 4, hits: [Hit(step: 1)])
    let before = r
    for step in [-1, 4, .min, .max] {
        r.toggle(step: step)
        r.upsert(Hit(step: step))
        r.setVelocity(0.5, step: step)
        #expect(r.hit(at: step) == nil)
    }
    #expect(r == before)
}

@Test func upsertReplacesInsertsSortedAndClamps() {
    var r = Ring(voice: .kick, stepCount: 4, hits: [Hit(step: 2)])
    r.upsert(Hit(step: 2, velocity: 0.3, offset: 0.1))   // replaces even when quieter
    r.upsert(Hit(step: 0, velocity: 5, offset: 0.5))
    #expect(r.hits == [Hit(step: 0, velocity: 1, offset: 0.5.nextDown), Hit(step: 2, velocity: 0.3, offset: 0.1)])
}

@Test func remapWrapsLateHitsToStepZero() {
    var r = Ring(voice: .kick, stepCount: 16, hits: [Hit(step: 15, velocity: 0.6)])
    r.setStepCount(4)
    #expect(r.hits == [Hit(step: 0, velocity: 0.6)])
}

@Test func settingTheSameStepCountKeepsMicroTiming() {
    var r = Ring(voice: .kick, stepCount: 32, hits: [Hit(step: 3, offset: 0.2)])
    let before = r
    r.setStepCount(32)
    r.setStepCount(40)   // clamps to the current count
    #expect(r == before)
}

@Test func ringJSONMayOmitStyleMuteAndSolo() throws {
    let json = #"{"id":"\#(UUID().uuidString)","voice":"ride","stepCount":8,"hits":[]}"#
    let r = try JSONDecoder().decode(Ring.self, from: Data(json.utf8))
    #expect(r.style == .dots)
    #expect(!r.isMuted && !r.isSoloed)
}

private func decodeRing(stepCount: Int = 8, hits: String) throws -> Ring {
    let json = #"""
    {"id":"\#(UUID().uuidString)","voice":"kick","stepCount":\#(stepCount),"isMuted":true,"isSoloed":true,
     "style":"dots","hits":[\#(hits)]}
    """#
    return try JSONDecoder().decode(Ring.self, from: Data(json.utf8))
}

@Test func decodingKeepsValuesAtTheirLimits() throws {
    let r = try decodeRing(stepCount: 32, hits: #"""
    {"step":31,"velocity":1,"offset":0.49},{"step":0,"velocity":0.05,"offset":-0.5}
    """#)
    #expect(r.stepCount == 32)
    #expect(r.hits == [Hit(step: 0, velocity: 0.05, offset: -0.5), Hit(step: 31, velocity: 1, offset: 0.49)])
    #expect(r.isMuted && r.isSoloed && r.style == .dots)
    #expect(try decodeRing(stepCount: 2, hits: "").stepCount == 2)
}

/// Clamping to the last offset below 0.5 must not make a ring that cannot be opened again.
@Test func clampedHitsSurviveJSON() throws {
    let r = Ring(voice: .kick, stepCount: 4, hits: [Hit(step: 0, velocity: 0, offset: 9),
                                                    Hit(step: 1, velocity: 9, offset: -9)])
    #expect(try JSONDecoder().decode(Ring.self, from: JSONEncoder().encode(r)) == r)
}

/// Repairing these instead would lose the hits for good at the next autosave.
@Test(arguments: [
    (1, ""), (0, ""), (33, ""), (-4, ""),
    (8, #"{"step":8,"velocity":1,"offset":0}"#), (8, #"{"step":-1,"velocity":1,"offset":0}"#),
    (8, #"{"step":0,"velocity":0.04,"offset":0}"#), (8, #"{"step":0,"velocity":1.01,"offset":0}"#),
    (8, #"{"step":0,"velocity":1,"offset":0.5}"#), (8, #"{"step":0,"velocity":1,"offset":-0.51}"#),
    (8, #"{"step":2,"velocity":0.2,"offset":0},{"step":2,"velocity":0.8,"offset":0}"#),
])
func decodingRefusesABadRing(stepCount: Int, hits: String) {
    #expect { try decodeRing(stepCount: stepCount, hits: hits) } throws: {
        if case DecodingError.dataCorrupted = $0 { true } else { false }
    }
}
