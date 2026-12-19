import DrumCore
import Testing

@Suite struct DescriptionTests {
    private func ring(_ voice: VoiceRole, _ hits: [Int]) -> Ring {
        Ring(voice: voice, stepCount: 16, hits: hits.map { Hit(step: $0) })
    }

    @Test func spokenHits() {
        #expect(ring(.snare, [4, 12]).spokenHits == "16 steps, hits on 5 and 13")
        #expect(ring(.kick, [0]).spokenHits == "16 steps, hits on 1")
        #expect(ring(.kick, [0, 2, 10]).spokenHits == "16 steps, hits on 1, 3 and 11")
        #expect(ring(.kick, []).spokenHits == "16 steps, no hits")
        var muted = ring(.kick, []); muted.isMuted = true
        #expect(muted.spokenHits == "16 steps, no hits, muted")
        var soloed = ring(.kick, []); soloed.isSoloed = true
        #expect(soloed.spokenHits == "16 steps, no hits, solo")
    }

    @Test func spokenStep() {
        var ring = ring(.kick, [4])
        ring.setVelocity(0.5, step: 4)
        #expect(ring.spokenStep(4) == "Step 5, hit, 50 percent")
        #expect(ring.spokenStep(0) == "Step 1, empty")
    }

    @Test func summaries() {
        #expect(ring(.kick, [0, 1]).summary == "2 hits, shape")
        #expect(ring(.ride, [0]).summary == "1 hit, dots")
        #expect(ring(.snare, []).summary == "no hits, shape")
    }

    @Test func feelSummary() {
        #expect(Feel().summary == "Straight")
        #expect(Feel(swing: 0.58).summary == "Swing 58%")
        #expect(Feel(humanizeTiming: 0.2).summary == "Humanized")
        #expect(Feel(swing: 0.6, humanizeVelocity: 0.2).summary == "Swing 60%")
    }
}
