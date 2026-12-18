/// Where hits fall in the bar. All positions are in beats (quarter notes).
public enum Timing {
    /// The hit's beat within the bar, always in `0..<barLength`. A hit pulled ahead of the downbeat wraps to the end
    /// of the bar. Swing delays odd steps, and only on rings with an even step count.
    /// A bar without a positive length puts everything on its downbeat.
    public static func position(of hit: Hit, stepCount: Int, barLength: Double, swing: Double) -> Double {
        guard barLength > 0 else { return 0 }
        // Multiply before dividing: then only the division rounds, and rings that meet land on exactly the same beat.
        var position = (Double(hit.step) + hit.offset) * barLength / Double(stepCount)
        if stepCount.isMultiple(of: 2), !hit.step.isMultiple(of: 2) {
            position += (2 * swing - 1) * barLength / Double(stepCount)
        }
        position = position.truncatingRemainder(dividingBy: barLength)
        if position < 0 { position += barLength }
        // Adding the bar to a tiny negative position can round up to the bar length itself, which is the downbeat.
        return position < barLength ? position : 0
    }
}

/// A hit that sounds, placed in its bar.
public struct RingHit: Equatable, Sendable {
    /// Beat within the bar.
    public var beat: Double
    public var velocity: Double
    public var voice: VoiceRole
    /// Index into `Box.rings`.
    public var ringIndex: Int
    public var step: Int

    public init(beat: Double, velocity: Double, voice: VoiceRole, ringIndex: Int, step: Int) {
        self.beat = beat
        self.velocity = velocity
        self.voice = voice
        self.ringIndex = ringIndex
        self.step = step
    }
}

extension Box {
    /// Every hit that sounds in one bar, ordered by beat, then ring, then step. Allocates, so never call it while
    /// rendering audio.
    public func ringHits() -> [RingHit] {
        var hits: [RingHit] = []
        forEachAudibleHit { hits.append($0) }
        return hits.sorted { ($0.beat, $0.ringIndex, $0.step) < ($1.beat, $1.ringIndex, $1.step) }
    }

    /// Calls `body` once per hit that sounds, in ring then step order, not beat order. If any ring is soloed only
    /// soloed rings sound; muted rings never do. Runs on the audio render path: it must not allocate.
    func forEachAudibleHit(_ body: (RingHit) -> Void) {
        let barLength = meter.quarterNotesPerBar
        let anySoloed = rings.contains { $0.isSoloed }
        for ringIndex in rings.indices {
            let ring = rings[ringIndex]
            if ring.isMuted || (anySoloed && !ring.isSoloed) { continue }
            for hit in ring.hits {
                body(RingHit(beat: Timing.position(of: hit, stepCount: ring.stepCount, barLength: barLength,
                                                   swing: feel.swing),
                             velocity: hit.velocity, voice: ring.voice, ringIndex: ringIndex, step: hit.step))
            }
        }
    }
}
