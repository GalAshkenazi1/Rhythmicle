/// A sound to start at an absolute beat.
public struct ScheduledEvent: Equatable, Sendable {
    /// On the same beat line as `BarPlan.startBeat`.
    public var beat: Double
    public var voice: VoiceRole
    public var gain: Float
    public var velocity: Double
    /// Index into `Box.rings`, or `countInRingIndex` for a count-in click.
    public var ringIndex: Int
    /// The step of the ring, or which beat of the bar a count-in click is on.
    public var step: Int

    /// Count-in clicks belong to no ring.
    public static let countInRingIndex = -1

    public init(beat: Double, voice: VoiceRole, gain: Float, velocity: Double, ringIndex: Int, step: Int = 0) {
        self.beat = beat
        self.voice = voice
        self.gain = gain
        self.velocity = velocity
        self.ringIndex = ringIndex
        self.step = step
    }
}

/// Turns a planned bar into events. Playback, export and MIDI all use it, so they all play the same thing.
public enum Scheduler {
    /// Appends the bar's events that fall in `window` (absolute beats), ordered by beat, then ring, then step. What
    /// `out` already holds is left alone.
    ///
    /// However a bar is cut into consecutive windows, each hit comes out exactly once. A plan that cannot be played
    /// (an unsupported meter, or a start or tempo that is not finite) gives no events, and neither does a real bar whose
    /// box is not in the song or has an unsupported meter itself.
    ///
    /// Runs on the audio render path: it must not trap, and allocates only if `out` has to grow, so reserve capacity.
    public static func events(for plan: BarPlan, in window: Range<Double>, song: Song,
                              into out: inout ContiguousArray<ScheduledEvent>) {
        // The last test rejects a start so large that adding the bar's length does not change it.
        guard plan.meter.isValid, plan.bpm.isFinite, plan.startBeat.isFinite, plan.endBeat > plan.startBeat
        else { return }
        let length = plan.lengthBeats

        if plan.isCountIn {
            appendClicks(for: plan, in: window, into: &out)
            return
        }
        guard let box = song.boxes.first(where: { $0.id == plan.boxID }), box.meter.isValid else { return }
        let first = out.count
        box.forEachAudibleHit { hit in
            // The box's meter may have been edited since the bar was planned.
            guard hit.beat < length else { return }
            let played = Humanizer.apply(to: hit, feel: box.feel, barIndex: plan.barIndex, bpm: plan.bpm)
            guard let beat = absoluteBeat(played.beat, in: plan), window.contains(beat) else { return }
            out.append(ScheduledEvent(beat: beat, voice: played.voice, gain: Loudness.gain(velocity: played.velocity),
                                      velocity: played.velocity, ringIndex: played.ringIndex, step: played.step))
            sinkLast(of: &out, downTo: first)
        }
    }

    private static func appendClicks(for plan: BarPlan, in window: Range<Double>,
                                     into out: inout ContiguousArray<ScheduledEvent>) {
        var index = 0
        while index < plan.meter.beats {
            guard let beat = absoluteBeat(Double(index) * 4 / Double(plan.meter.unit), in: plan),
                  beat < window.upperBound else { return }
            if beat >= window.lowerBound {
                let velocity = index == 0 ? 1.0 : 0.6
                out.append(ScheduledEvent(beat: beat, voice: .click, gain: Loudness.gain(velocity: velocity),
                                          velocity: velocity, ringIndex: ScheduledEvent.countInRingIndex, step: index))
            }
            index += 1
        }
    }

    /// Clamped into the bar before anything is compared with a window, so that a hit pushed over a bar line is still
    /// found by one window of its own bar. Nil if the beat is not finite.
    private static func absoluteBeat(_ beatInBar: Double, in plan: BarPlan) -> Double? {
        let beat = plan.startBeat + beatInBar
        guard beat.isFinite else { return nil }
        return min(max(beat, plan.startBeat), plan.endBeat.nextDown)
    }

    /// One step of an insertion sort by beat, because `sort()` may allocate. Hits arrive in ring then step order and
    /// equal beats are never swapped, so that order is kept among them.
    private static func sinkLast(of events: inout ContiguousArray<ScheduledEvent>, downTo first: Int) {
        var index = events.count - 1
        while index > first, events[index - 1].beat > events[index].beat {
            events.swapAt(index - 1, index)
            index -= 1
        }
    }
}
