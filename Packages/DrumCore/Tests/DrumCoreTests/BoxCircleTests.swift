import CoreGraphics
import DrumCore
import Foundation
import Testing

/// Where a box's hits are drawn, tapped and seen to flash.
@Suite struct BoxCircleTests {
    private let size = CGSize(width: 600, height: 600)

    private func box(_ rings: [Ring], meter: Meter = Meter(4, 4), swing: Double = 0.5) -> Box {
        Box(name: "A", meter: meter, rings: rings, feel: Feel(swing: swing))
    }

    private func ring(_ hits: [Int], steps: Int = 16) -> Ring {
        Ring(voice: .snare, stepCount: steps, hits: hits.map { Hit(step: $0) })
    }

    private func heard(_ box: Box, beat: Double, bpm: Double = 60, isCountIn: Bool = false) -> HeardPosition {
        HeardPosition(boxID: box.id, beatInBar: beat, barLength: box.meter.quarterNotesPerBar, barStartBeat: 8, bpm: bpm,
                      isCountIn: isCountIn)
    }

    // MARK: Places

    @Test func straightHitsAreOnTheirSteps() {
        let box = box([ring([0, 5, 15])])
        #expect(box.hitPositions(ring: 0) == [0, 5, 15])
        #expect(box.hitPositions(ring: 3) == [])
    }

    @Test func hitsAreDrawnWhereTheySound() {
        let swung = box([ring([4, 5]), ring([1], steps: 3)], swing: 0.6)
        #expect(abs(swung.hitPositions(ring: 0)[1] - 5.2) < 1e-9)
        #expect(swung.hitPositions(ring: 0)[0] == 4)
        #expect(abs(swung.hitPositions(ring: 1)[0] - 1) < 1e-9)
        let loose = box([Ring(voice: .kick, stepCount: 16, hits: [Hit(step: 4, offset: -0.25)])])
        #expect(abs(loose.hitPositions(ring: 0)[0] - 3.75) < 1e-9)
    }

    @Test func pointsLieOnTheRing() {
        let box = box([ring([0, 4]), ring([8])]), layout = CircleLayout(size: size, ringCount: 2)
        let points = box.hitPoints(ring: 0, layout: layout)
        #expect(points.count == 2)
        #expect(abs(points[0].x - 300) < 1e-9 && abs(points[0].y - (300 - layout.radius(forRing: 0))) < 1e-9)
        #expect(abs(points[1].x - (300 + layout.radius(forRing: 0))) < 1e-9 && abs(points[1].y - 300) < 1e-9)
    }

    @Test func everyStepCanBeTappedWhereItIsDrawn() {
        let box = box([ring(Array(0..<32), steps: 32), ring([1, 3], steps: 7), ring([], steps: 2)])
        let layout = CircleLayout(size: size, ringCount: 3)
        for (index, ring) in box.rings.enumerated() {
            for step in 0..<ring.stepCount {
                let target = box.target(at: layout.point(ring: index, position: Double(step), stepCount: ring.stepCount),
                                        layout: layout, outerRing: 0)
                #expect(target == StepTarget(ring: index, step: step))
            }
        }
    }

    /// With the most swing an odd hit lies exactly halfway to the next step.
    @Test func aTapOnASwungHitMeansThatHit() {
        let box = box([ring([1], steps: 8)], swing: 0.75), layout = CircleLayout(size: size, ringCount: 1)
        func tap(_ position: Double) -> Int? {
            box.target(at: layout.point(ring: 0, position: position, stepCount: 8), layout: layout, outerRing: 0)?.step
        }
        #expect(tap(1.5) == 1)
        #expect(tap(1.6) == 1)
        #expect(tap(1.9) == 2)
        #expect(tap(1) == 1)
        #expect(tap(0.4) == 0)
    }

    @Test func aTapOutsideMeansTheGivenRing() {
        let box = box([ring([]), ring([], steps: 4)]), layout = CircleLayout(size: size, ringCount: 2)
        let right = CGPoint(x: 595, y: 300)
        #expect(box.target(at: right, layout: layout, outerRing: 1) == StepTarget(ring: 1, step: 1))
        #expect(box.target(at: right, layout: layout, outerRing: nil) == nil)
        #expect(box.target(at: right, layout: layout, outerRing: 5) == nil)
        #expect(box.target(at: layout.center, layout: layout, outerRing: 0) == nil)
    }

    /// Beside the circle the same rule counts as on the ring: the nearest by angle, be it a step or a hit off its step.
    @Test func aTapOutsideMeansTheSwungHit() {
        let swung = box([ring([]), ring([1], steps: 8)], swing: 0.75)
        let layout = CircleLayout(size: size, ringCount: 2)
        func tap(_ position: Double, in box: Box) -> Int? {
            let onRing = layout.point(ring: 0, position: position, stepCount: 8)
            let outside = CGPoint(x: 300 + 1.15 * (onRing.x - 300), y: 300 + 1.15 * (onRing.y - 300))
            return box.target(at: outside, layout: layout, outerRing: 1)?.step
        }
        #expect([0.4, 1, 1.5, 1.6, 1.9].map { tap($0, in: swung) } == [0, 1, 1, 1, 2])
        // Early, across 12 o'clock.
        let early = box([ring([]), Ring(voice: .kick, stepCount: 8, hits: [Hit(step: 0, offset: -0.4)])])
        #expect([7.2, 7.4, 7.6, 0].map { tap($0, in: early) } == [7, 0, 0, 0])
    }

    // MARK: Audible rings

    @Test func audibleRingsAreTheOnesThatSound() {
        for flags in 0..<64 {
            var rings = [ring([0]), ring([0]), ring([0])]
            for index in rings.indices {
                rings[index].isMuted = flags >> index & 1 == 1
                rings[index].isSoloed = flags >> (index + 3) & 1 == 1
            }
            let box = box(rings)
            #expect(rings.indices.filter(box.isAudible(ring:)) == box.ringHits().map(\.ringIndex))
        }
        #expect(!box([ring([0])]).isAudible(ring: 1))
    }

    // MARK: Flashes

    @Test func aHitFlashesForAQuarterSecond() {
        let box = box([ring([4])]) // on beat 1
        func progress(_ beat: Double) -> Double? {
            box.flashes(at: heard(box, beat: beat), loops: false).first?.progress
        }
        #expect(progress(0.99) == nil)
        #expect(progress(1) == 0)
        #expect(abs((progress(1.125) ?? 0) - 0.5) < 1e-9)
        #expect(progress(1.25) == nil)
    }

    @Test func theTempoCounts() {
        let box = box([ring([4])])
        let flash = box.flashes(at: heard(box, beat: 1.25, bpm: 120), loops: false).first
        #expect(abs((flash?.progress ?? 0) - 0.5) < 1e-9)
    }

    @Test func aLateHitStillFlashesAfterTheBarLineIfTheBoxLoops() {
        let box = box([ring([15])]) // a quarter beat before the bar line
        #expect(box.flashes(at: heard(box, beat: 0.1, bpm: 120), loops: false).isEmpty)
        let flashes = box.flashes(at: heard(box, beat: 0.1, bpm: 120), loops: true)
        #expect(flashes.count == 1 && abs(flashes[0].progress - 0.7) < 1e-9)
    }

    @Test func onlyWhatSoundsFlashes() {
        var silent = ring([0]); silent.isMuted = true
        let box = box([ring([0]), silent])
        #expect(box.flashes(at: heard(box, beat: 0), loops: false).map(\.ring) == [0])
        #expect(box.flashes(at: heard(box, beat: 0, isCountIn: true), loops: false).isEmpty)
        #expect(self.box([ring([0])]).flashes(at: heard(box, beat: 0), loops: false).isEmpty, "Another box is heard")
    }

    /// A new meter counts from the next bar on. Until then the playhead goes by the old length, and so do the flashes.
    @Test func flashesFollowThePlayheadAfterAMeterChange() {
        var box = box([ring([8])])
        var position = heard(box, beat: 2)
        box.meter = Meter(7, 8)
        position.barLength = 4
        #expect(box.flashes(at: position, loops: false).first?.progress == 0)
    }

    @Test func loopsOnlyIfTheSameBoxWasHeardBefore() {
        let a = UUID(), b = UUID()
        func position(previous: PlayedBar?) -> PlaybackPosition {
            PlaybackPosition(isPlaying: true, absoluteBeat: 8, barStartBeat: 8, barLengthBeats: 4, bpm: 60, boxID: a,
                             queuedBoxID: nil, isCountIn: false, hostTimeSeconds: 10, mode: .jam, previousBar: previous)
        }
        func loops(_ box: UUID?, countIn: Bool = false, at time: Double = 10) -> Bool {
            let position = position(previous: box.map {
                PlayedBar(boxID: $0, startBeat: 4, lengthBeats: 4, bpm: 60, isCountIn: countIn)
            })
            return position.heard(at: time, latency: 0).map(position.repeatsBox) ?? false
        }
        #expect(loops(a))
        #expect(!loops(b))
        #expect(!loops(nil))
        #expect(!loops(a, countIn: true))
        #expect(!loops(a, at: 9.9), "What came before the previous bar is not known")
    }

    // MARK: Sizes

    @Test func sizesFollowTheGuide() {
        let layout = CircleLayout(size: size, ringCount: 3) // R = 250, gap = 60
        let sizes = CircleSizes(layout: layout, ringCount: 3)
        #expect(sizes.radius == 250 && abs(sizes.gap - 60) < 1e-9)
        #expect(abs(sizes.hitRadius(ring: 0, stepCount: 16, style: .shape) - 9) < 1e-9)
        #expect(abs(sizes.hitRadius(ring: 0, stepCount: 16, style: .dots) - 6) < 1e-9)
        // Close together the dots shrink, but stay visible.
        let crowded = CircleSizes(layout: CircleLayout(size: CGSize(width: 440, height: 440), ringCount: 8), ringCount: 8)
        #expect(crowded.hitRadius(ring: 7, stepCount: 32, style: .shape) == 3)
        let single = CircleSizes(layout: CircleLayout(size: size, ringCount: 1), ringCount: 1)
        #expect(abs(single.gap - 60) < 1e-9)
    }

    @Test func thumbnailDotsFitTheirRing() {
        let small = CGSize(width: 52, height: 52)
        let three = CircleSizes(layout: CircleLayout(size: small, ringCount: 3, outerInset: 4), ringCount: 3)
        #expect(abs(three.thumbnailDotRadius(ring: 0, stepCount: 16) - 1.65) < 1e-9)
        let eight = CircleSizes(layout: CircleLayout(size: small, ringCount: 8, outerInset: 4), ringCount: 8)
        #expect(eight.thumbnailDotRadius(ring: 7, stepCount: 32) == 0.75)
    }

    @Test func quietHitsStayVisible() {
        #expect(CircleSizes.hitOpacity(velocity: 1) == 1)
        #expect(abs(CircleSizes.hitOpacity(velocity: 0.5) - 0.675) < 1e-9)
        #expect(CircleSizes.hitOpacity(velocity: 0.05) == 0.45)
    }

    @Test(arguments: [(Meter(4, 4), 16, 4), (Meter(7, 8), 14, 2), (Meter(12, 8), 24, 2), (Meter(5, 16), 5, 1),
                      (Meter(3, 2), 24, 8), (Meter(32, 2), 32, 1), (Meter(1, 16), 1, 1)])
    func bezelTicksFollowTheMeter(meter: Meter, count: Int, perBeat: Int) {
        #expect(meter.bezelTicks.count == count && meter.bezelTicks.perBeat == perBeat)
    }
}
