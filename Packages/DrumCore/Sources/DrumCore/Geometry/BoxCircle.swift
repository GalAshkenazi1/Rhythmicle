import CoreGraphics

/// A step that a tap on the circle means.
public struct StepTarget: Sendable, Equatable {
    public var ring: Int
    public var step: Int

    public init(ring: Int, step: Int) {
        self.ring = ring
        self.step = step
    }
}

/// A hit that has just been heard.
public struct HitFlash: Sendable, Equatable {
    public var ring: Int
    /// Index into the ring's hits.
    public var hit: Int
    /// From 0, when it is heard, up to 1, when the flash is over.
    public var progress: Double
}

extension Box {
    // MARK: Places

    /// Where each hit of a ring is drawn, in steps: where it sounds, so with its swing and micro-timing. The playhead, the
    /// dot and the sound then always meet. Empty if there is no such ring.
    public func hitPositions(ring index: Int) -> [Double] {
        guard rings.indices.contains(index) else { return [] }
        let ring = rings[index]
        return ring.hits.map { position(of: $0, in: ring) }
    }

    /// The same places in a view. For a ring drawn as a shape these are its corners.
    public func hitPoints(ring index: Int, layout: CircleLayout) -> [CGPoint] {
        hitPositions(ring: index).map { layout.point(ring: index, position: $0, stepCount: rings[index].stepCount) }
    }

    /// The step a tap means. Outside the outermost ring that is the nearest step by angle on `outerRing`, or nothing if
    /// that is nil.
    public func target(at p: CGPoint, layout: CircleLayout, outerRing: Int?) -> StepTarget? {
        if let found = layout.hitTest(p, stepCounts: rings.map(\.stepCount)) {
            // A hit may be drawn away from its step, so whichever lies nearer counts: the step, or a hit.
            let ring = rings[found.ring]
            func distance(_ position: Double) -> CGFloat {
                let point = layout.point(ring: found.ring, position: position, stepCount: ring.stepCount)
                return hypot(point.x - p.x, point.y - p.y)
            }
            var step = found.step
            var nearest = distance(ring.hit(at: step).map { position(of: $0, in: ring) } ?? Double(step))
            for hit in ring.hits {
                let distance = distance(position(of: hit, in: ring))
                if distance < nearest { (step, nearest) = (hit.step, distance) }
            }
            return StepTarget(ring: found.ring, step: step)
        }
        guard let outerRing, rings.indices.contains(outerRing) else { return nil }
        return layout.stepOutside(p, stepCount: rings[outerRing].stepCount).map { StepTarget(ring: outerRing, step: $0) }
    }

    private func position(of hit: Hit, in ring: Ring) -> Double {
        Timing.position(of: hit, stepCount: ring.stepCount, barLength: Double(ring.stepCount), swing: feel.swing)
    }

    // MARK: Playing

    /// False if the ring is muted, or if only others are soloed.
    public func isAudible(ring index: Int) -> Bool {
        guard rings.indices.contains(index), !rings[index].isMuted else { return false }
        return rings[index].isSoloed || !rings.contains { $0.isSoloed }
    }

    /// The hits that the playhead has passed in the last quarter of a second. None during the count-in, when the rings
    /// are silent, or while another box is heard.
    ///
    /// - Parameter loops: Whether this box was also heard in the bar before, so that its last hits still count.
    public func flashes(at heard: HeardPosition, loops: Bool) -> [HitFlash] {
        guard heard.boxID == id, !heard.isCountIn, heard.barLength > 0, heard.bpm > 0 else { return [] }
        let duration = 0.25
        let barSeconds = heard.barLength * 60 / heard.bpm
        let playhead = heard.beatInBar / heard.barLength
        var flashes: [HitFlash] = []
        for ring in rings.indices where isAudible(ring: ring) {
            for (hit, position) in hitPositions(ring: ring).enumerated() {
                var turn = playhead - position / Double(rings[ring].stepCount)
                if turn < 0, loops { turn += 1 }
                let progress = turn * barSeconds / duration
                if progress >= 0, progress < 1 { flashes.append(HitFlash(ring: ring, hit: hit, progress: progress)) }
            }
        }
        return flashes
    }
}

extension PlaybackPosition {
    /// Whether the bar before the one that is heard was the same box. False if that is not known.
    public func repeatsBox(_ heard: HeardPosition) -> Bool {
        guard let previousBar, heard.barStartBeat == barStartBeat else { return false }
        return previousBar.boxID == heard.boxID && !previousBar.isCountIn
    }
}
