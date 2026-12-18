/// Small timing and velocity variations that make a loop sound played. They depend only on the bar index, ring and
/// step, so an export matches what was heard.
public enum Humanizer {
    /// Moves the hit by up to ±20 ms and its velocity by up to ±0.3, scaled by `feel`. `barIndex` may be negative
    /// (count-in bars).
    ///
    /// The returned beat can fall slightly outside the bar; the scheduler clamps it. An amount of zero leaves that
    /// value exactly as it was. Runs on the audio render path: it must not allocate or trap.
    public static func apply(to hit: RingHit, feel: Feel, barIndex: Int, bpm: Double) -> RingHit {
        var random = SeededRandom(seed: seed(barIndex: barIndex, ringIndex: hit.ringIndex, step: hit.step))
        // Always draw both, timing first, so that changing one amount never changes the other's jitter.
        let timing = random.unit()
        let velocity = random.unit()

        var result = hit
        if feel.humanizeTiming != 0 {
            result.beat += timing * feel.humanizeTiming * 0.020 * bpm / 60
        }
        if feel.humanizeVelocity != 0 {
            result.velocity = (hit.velocity + velocity * feel.humanizeVelocity * 0.3).clamped(to: Limits.velocity)
        }
        return result
    }

    private static func seed(barIndex: Int, ringIndex: Int, step: Int) -> UInt64 {
        // `truncatingIfNeeded` keeps the bits of a negative number, where a plain conversion would trap.
        UInt64(truncatingIfNeeded: barIndex) &* 0x100000001B3
            ^ UInt64(truncatingIfNeeded: ringIndex) &* 0x9E3779B1
            ^ UInt64(truncatingIfNeeded: step)
    }
}
