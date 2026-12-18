import Testing
@testable import DrumCore

@Test func splitMixKnownValue() {
    var r = SeededRandom(seed: 0)
    #expect(r.next() == 0xE220A8397B1DCDAF)
}
@Test func zeroHumanizeIsIdentity() {
    let h = RingHit(beat: 1, velocity: 0.8, voice: .snare, ringIndex: 1, step: 4)
    #expect(Humanizer.apply(to: h, feel: Feel(), barIndex: 3, bpm: 120) == h)
}
@Test func humanizeIsDeterministicAndBounded() {
    let feel = Feel(swing: 0.5, humanizeTiming: 1, humanizeVelocity: 1)
    for bar in 0..<200 {
        let h = RingHit(beat: 2, velocity: 0.9, voice: .kick, ringIndex: 0, step: 8)
        let a = Humanizer.apply(to: h, feel: feel, barIndex: bar, bpm: 120)
        #expect(a == Humanizer.apply(to: h, feel: feel, barIndex: bar, bpm: 120))
        #expect(abs(a.beat - 2) <= 0.020 * 120 / 60 + 1e-12)       // ±20 ms in beats
        #expect(a.velocity >= 0.05 && a.velocity <= 1.0 && abs(a.velocity - 0.9) <= 0.3 + 1e-12)
    }
}
@Test func gainIsVelocitySquared() {
    #expect(Loudness.gain(velocity: 1) == 1); #expect(Loudness.gain(velocity: 0.5) == 0.25)
}

// `==` treats -0.0 and 0.0 as equal, so compare the bits. A velocity outside the allowed range must not be clamped.
@Test func zeroHumanizeKeepsEveryBit() {
    for (beat, velocity) in [(-0.0, 0.8), (0.1, 0.01), (3.999, 1.5), (.nan, .nan)] {
        let h = RingHit(beat: beat, velocity: velocity, voice: .kick, ringIndex: 0, step: 0)
        let a = Humanizer.apply(to: h, feel: Feel(), barIndex: -2, bpm: .infinity)
        #expect(a.beat.bitPattern == h.beat.bitPattern)
        #expect(a.velocity.bitPattern == h.velocity.bitPattern)
    }
}
// Moving one slider must not reshuffle what the other one does.
@Test func timingAndVelocityJitterAreIndependent() {
    let h = RingHit(beat: 2, velocity: 0.5, voice: .kick, ringIndex: 2, step: 5)
    func apply(_ timing: Double, _ velocity: Double) -> RingHit {
        Humanizer.apply(to: h, feel: Feel(swing: 0.5, humanizeTiming: timing, humanizeVelocity: velocity),
                        barIndex: 7, bpm: 120)
    }
    let both = apply(1, 1)
    #expect(both.beat != h.beat && both.velocity != h.velocity)
    #expect(apply(1, 0) == RingHit(beat: both.beat, velocity: 0.5, voice: .kick, ringIndex: 2, step: 5))
    #expect(apply(0, 1) == RingHit(beat: 2, velocity: both.velocity, voice: .kick, ringIndex: 2, step: 5))
}
// Pins the seed formula and draw order: changing either would change how saved songs sound.
@Test func humanizeFollowsTheSeedFormula() {
    var random = SeededRandom(seed: 3 &* 0x100000001B3 ^ 2 &* 0x9E3779B1 ^ 5)
    let timing = random.unit(), velocity = random.unit()
    let h = RingHit(beat: 2, velocity: 0.5, voice: .kick, ringIndex: 2, step: 5)
    let a = Humanizer.apply(to: h, feel: Feel(swing: 0.5, humanizeTiming: 1, humanizeVelocity: 1), barIndex: 3,
                            bpm: 90)
    #expect(abs(a.beat - (2 + timing * 0.020 * 90 / 60)) < 1e-12)
    #expect(abs(a.velocity - (0.5 + velocity * 0.3)) < 1e-12)
}
@Test func countInBarsGetTheirOwnJitter() {
    let feel = Feel(swing: 0.5, humanizeTiming: 1, humanizeVelocity: 1)
    let h = RingHit(beat: 2, velocity: 0.5, voice: .kick, ringIndex: 0, step: 8)
    let beats = (-2...1).map { Humanizer.apply(to: h, feel: feel, barIndex: $0, bpm: 120).beat }
    #expect(Set(beats).count == 4)
}
@Test func noInputTraps() {
    let integers = [Int.min, -1, 0, 1, Int.max]
    let doubles = [-Double.infinity, -.greatestFiniteMagnitude, -0.0, 120, .greatestFiniteMagnitude, .infinity, .nan]
    for bar in integers {
        for ring in integers {
            for step in integers {
                for x in doubles {
                    let h = RingHit(beat: x, velocity: x, voice: .kick, ringIndex: ring, step: step)
                    let feel = Feel(swing: x, humanizeTiming: x, humanizeVelocity: x)
                    _ = Humanizer.apply(to: h, feel: feel, barIndex: bar, bpm: x)
                }
            }
        }
    }
    for x in doubles { _ = Loudness.gain(velocity: x) }
}
