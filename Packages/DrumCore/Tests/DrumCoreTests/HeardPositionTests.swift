import DrumCore
import Foundation
import Testing

/// At host time 10 s box B, 7/8 at 60 BPM, has just begun. Before it came a bar of box A, 4/4 at 120 BPM.
@Suite struct HeardPositionTests {
    private let a = UUID(), b = UUID()

    private func position(beat: Double = 8, countInBefore: Bool = false, hasPrevious: Bool = true) -> PlaybackPosition {
        PlaybackPosition(
            isPlaying: true, absoluteBeat: beat, barStartBeat: 8, barLengthBeats: 3.5, bpm: 60, boxID: b,
            queuedBoxID: nil, isCountIn: false, hostTimeSeconds: 10, mode: .jam,
            previousBar: hasPrevious
                ? PlayedBar(boxID: a, startBeat: 4, lengthBeats: 4, bpm: 120, isCountIn: countInBefore) : nil)
    }

    private func expect(_ heard: HeardPosition?, _ box: UUID, _ beat: Double, length: Double, start: Double, bpm: Double,
                        countIn: Bool = false, at location: SourceLocation = #_sourceLocation) {
        #expect(heard?.boxID == box && heard?.barLength == length && heard?.barStartBeat == start && heard?.bpm == bpm
            && heard?.isCountIn == countIn, "\(String(describing: heard))", sourceLocation: location)
        #expect(abs((heard?.beatInBar ?? -1) - beat) < 1e-9, sourceLocation: location)
    }

    @Test func steadyPlayback() {
        expect(position(beat: 10).heard(at: 10.5, latency: 0.2), b, 2.3, length: 3.5, start: 8, bpm: 60)
    }

    @Test func theTrainersIncreaseIsThatOfTheBarThatIsHeard() {
        var position = position()
        position.trainerIncrease = 4
        position.previousBar?.trainerIncrease = 2
        #expect(position.heard(at: 10, latency: 0.2)?.trainerIncrease == 2)
        #expect(position.heard(at: 10.3, latency: 0.2)?.trainerIncrease == 4)
    }

    @Test func zeroLatency() {
        expect(position().heard(at: 10, latency: 0), b, 0, length: 3.5, start: 8, bpm: 60)
        expect(position(beat: 9).heard(at: 10.25, latency: 0), b, 1.25, length: 3.5, start: 8, bpm: 60)
    }

    /// The last 200 ms of box A are still on their way, at its own tempo and length.
    @Test func justAfterABarLineThePreviousBarIsHeard() {
        expect(position().heard(at: 10, latency: 0.2), a, 3.6, length: 4, start: 4, bpm: 120)
        expect(position().heard(at: 10.1, latency: 0.2), a, 3.8, length: 4, start: 4, bpm: 120)
        expect(position().heard(at: 10.25, latency: 0.25), b, 0, length: 3.5, start: 8, bpm: 60)
        expect(position().heard(at: 10.3, latency: 0.2), b, 0.1, length: 3.5, start: 8, bpm: 60)
    }

    @Test func theCountInIsHeardAfterBarOneHasBegun() {
        expect(position(countInBefore: true).heard(at: 10, latency: 0.2), a, 3.6, length: 4, start: 4, bpm: 120,
               countIn: true)
    }

    /// Nothing is heard yet, so it waits at the start.
    @Test func inTheFirstBarThereIsNothingBefore() {
        expect(position(hasPrevious: false).heard(at: 10, latency: 0.2), b, 0, length: 3.5, start: 8, bpm: 60)
    }

    @Test func latencyLongerThanABarStopsAtItsStart() {
        expect(position().heard(at: 10, latency: 5), a, 0, length: 4, start: 4, bpm: 120)
    }

    /// If a block is late, the next bar is not known yet.
    @Test func neverReachesTheEndOfTheBar() throws {
        let heard = try #require(position(beat: 11.4).heard(at: 12, latency: 0))
        #expect(heard.boxID == b && heard.beatInBar < 3.5 && heard.beatInBar > 3.4999)
    }

    @Test func nothingIsHeardWhileStopped() {
        #expect(PlaybackPosition.stopped.heard(at: 10, latency: 0.2) == nil)
        var stopped = PlaybackPosition.stopped
        stopped.boxID = a
        #expect(stopped.heard(at: 10, latency: 0.2) == nil)
        var broken = position()
        broken.bpm = 0
        #expect(broken.heard(at: 10, latency: 0.2) == nil)
        broken = position()
        broken.barLengthBeats = 0
        #expect(broken.heard(at: 10, latency: 0.2) == nil)
        broken = position()
        broken.previousBar?.lengthBeats = 0
        #expect(broken.heard(at: 10, latency: 0.2)?.boxID == b)
    }
}
