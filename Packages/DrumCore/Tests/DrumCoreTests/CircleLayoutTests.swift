import CoreGraphics
import DrumCore
import Testing

@Suite struct CircleLayoutTests {
    private let layout = CircleLayout(size: CGSize(width: 350, height: 350), ringCount: 4)
    private let fourRings = [16, 16, 16, 16]

    private func isClose(_ a: CGFloat, _ b: CGFloat, within tolerance: CGFloat = 1e-9) -> Bool {
        abs(a - b) < tolerance
    }

    /// The point at a distance from the centre; `turn` is a fraction of the way round, clockwise from 12 o'clock.
    private func point(in layout: CircleLayout, distance: CGFloat, turn: Double) -> CGPoint {
        CGPoint(x: layout.center.x + distance * CGFloat(sin(turn * 2 * .pi)),
                y: layout.center.y - distance * CGFloat(cos(turn * 2 * .pi)))
    }

    // MARK: Drawing

    @Test func stepZeroIsTwelveOClock() {
        for ring in 0..<4 {
            let point = layout.point(ring: ring, position: 0, stepCount: 16)
            #expect(point.x == layout.center.x)
            #expect(point.y == layout.center.y - layout.radius(forRing: ring))
        }
    }

    @Test func quarterIsThreeOClock() {
        let point = layout.point(ring: 1, position: 4, stepCount: 16)
        #expect(isClose(point.x, layout.center.x + layout.radius(forRing: 1)))
        #expect(isClose(point.y, layout.center.y))
    }

    @Test func playheadAngle() {
        #expect(CircleLayout.angle(beatInBar: 1, barLength: 4) == .pi / 2)
        #expect(CircleLayout.angle(beatInBar: 0, barLength: 4) == 0)
        #expect(CircleLayout.angle(beatInBar: 1.75, barLength: 3.5) == .pi)
    }

    @Test func angleStaysWithinOneTurn() {
        #expect(CircleLayout.angle(beatInBar: 4, barLength: 4) == 0)
        #expect(CircleLayout.angle(beatInBar: 5, barLength: 4) == .pi / 2)
        #expect(CircleLayout.angle(beatInBar: -1, barLength: 4) == 1.5 * .pi)
        #expect(CircleLayout.angle(beatInBar: -1e-300, barLength: 4) == 0)
        #expect(CircleLayout.angle(beatInBar: (4.0).nextDown, barLength: 4) < 2 * .pi)
    }

    @Test func ringGapIsLimited() {
        let two = CircleLayout(size: CGSize(width: 820, height: 820), ringCount: 2)
        let outer = two.radius(forRing: 0)
        #expect(isClose(outer - two.radius(forRing: 1), 0.24 * outer))

        let eight = CircleLayout(size: CGSize(width: 820, height: 820), ringCount: 8)
        #expect(isClose(eight.radius(forRing: 7), 0.28 * outer))
        for ring in 1..<8 {
            #expect(isClose(eight.radius(forRing: ring - 1) - eight.radius(forRing: ring), 0.72 * outer / 7))
        }
    }

    @Test func defaultInsetLeavesRoomForTheComet() {
        let outer = CircleLayout(size: CGSize(width: 820, height: 820), ringCount: 4).radius(forRing: 0)
        #expect(isClose(outer, 341.7, within: 0.05))
        #expect(1.2 * outer <= 410)
    }

    @Test func theShorterSideLimitsTheCircle() {
        for size in [CGSize(width: 600, height: 240), CGSize(width: 240, height: 600)] {
            let layout = CircleLayout(size: size, ringCount: 1)
            #expect(layout.center == CGPoint(x: size.width / 2, y: size.height / 2))
            #expect(isClose(layout.radius(forRing: 0), 100))
        }
    }

    @Test func insetAndInnerRadiusCanBeSet() {
        let thumbnail = CircleLayout(size: CGSize(width: 52, height: 52), ringCount: 6, outerInset: 4,
                                     innerRadiusFraction: 0.5)
        #expect(thumbnail.radius(forRing: 0) == 22)
        #expect(isClose(thumbnail.radius(forRing: 5), 11))
    }

    @Test func positionsOutsideTheBarWrapRound() {
        for (position, same) in [(-0.25, 15.75), (16.25, 0.25), (-17, 15), (33, 1)] {
            let a = layout.point(ring: 0, position: position, stepCount: 16)
            let b = layout.point(ring: 0, position: same, stepCount: 16)
            #expect(isClose(a.x, b.x) && isClose(a.y, b.y), "\(position)")
        }
    }

    // MARK: Taps

    @Test func hitTestFindsStep() {
        for stepCount in [3, 16, 32] {
            let stepCounts = Array(repeating: stepCount, count: 4)
            for ring in 0..<4 {
                for step in 0..<stepCount {
                    let point = layout.point(ring: ring, position: Double(step), stepCount: stepCount)
                    let hit = layout.hitTest(point, stepCounts: stepCounts)
                    #expect(hit?.ring == ring && hit?.step == step, "ring \(ring), step \(step) of \(stepCount)")
                }
            }
        }
    }

    @Test func eachRingUsesItsOwnStepCount() {
        for (ring, step) in [(0, 8), (1, 2), (2, 4), (3, 16)] {
            let hit = layout.hitTest(point(in: layout, distance: layout.radius(forRing: ring), turn: 0.5),
                                     stepCounts: [16, 4, 8, 32])
            #expect(hit?.ring == ring && hit?.step == step)
        }
    }

    @Test func centreTapIsNil() {
        #expect(layout.hitTest(layout.center, stepCounts: fourRings) == nil)
        #expect(layout.stepOutside(layout.center, stepCount: 16) == nil)
    }

    /// The tolerance reaches past the centre here, but the centre has no direction, so it has no step.
    @Test func centreOfASmallCircleIsNil() {
        let small = CircleLayout(size: CGSize(width: 52, height: 52), ringCount: 4, outerInset: 4)
        #expect(small.hitTest(small.center, stepCounts: fourRings) == nil)
        #expect(small.stepOutside(small.center, stepCount: 16) == nil)
    }

    @Test func tapBetweenRingsPicksNearer() {
        // Tolerance 0: on a large circle the space between two rings belongs to them all the same.
        for tolerance: CGFloat in [0, 22] {
            for ring in 0..<3 {
                let outer = layout.radius(forRing: ring), inner = layout.radius(forRing: ring + 1)
                let middle = (outer + inner) / 2
                let above = layout.hitTest(point(in: layout, distance: middle + 1, turn: 0.25), stepCounts: fourRings,
                                           tolerance: tolerance)
                let below = layout.hitTest(point(in: layout, distance: middle - 1, turn: 0.25), stepCounts: fourRings,
                                           tolerance: tolerance)
                #expect(above?.ring == ring && above?.step == 4)
                #expect(below?.ring == ring + 1 && below?.step == 4)
            }
        }
    }

    @Test func toleranceLimitsTheInsideAndOutside() {
        let outer = layout.radius(forRing: 0), inner = layout.radius(forRing: 3)
        func ring(at distance: CGFloat) -> Int? {
            layout.hitTest(point(in: layout, distance: distance, turn: 0.25), stepCounts: fourRings)?.ring
        }
        #expect(ring(at: outer + 21.9) == 0)
        #expect(ring(at: outer + 22.1) == nil)
        #expect(ring(at: inner - 21.9) == 3)
        #expect(ring(at: inner - 22.1) == nil)
    }

    @Test func justBeforeTwelveOClockIsStepZero() {
        let radius = layout.radius(forRing: 0)
        for (position, step) in [(15.4, 15), (15.6, 0), (15.999, 0), (0.4, 0), (0.6, 1)] {
            let turn = position / 16
            let onRing = point(in: layout, distance: radius, turn: turn)
            #expect(layout.hitTest(onRing, stepCounts: fourRings)?.step == step)
            #expect(layout.stepOutside(point(in: layout, distance: radius + 30, turn: turn), stepCount: 16) == step)
        }
    }

    @Test func tapOutsideFindsTheStep() {
        let outer = layout.radius(forRing: 0)
        for step in 0..<32 {
            let turn = Double(step) / 32
            for distance in [outer + 22.1, outer + 100, 10_000] {
                #expect(layout.stepOutside(point(in: layout, distance: distance, turn: turn), stepCount: 32) == step)
            }
            #expect(layout.stepOutside(point(in: layout, distance: outer, turn: turn), stepCount: 32) == nil)
        }
    }

    /// From the innermost ring outwards every point belongs to exactly one of the two, right up to the boundary.
    @Test func hitTestAndStepOutsideMeetWithoutAGap() {
        for side: CGFloat in [1, 52, 350, 820] {
            for ringCount in [1, 2, 8] {
                let layout = CircleLayout(size: CGSize(width: side, height: side), ringCount: ringCount)
                let stepCounts = Array(repeating: 16, count: ringCount)
                let innermost = layout.radius(forRing: ringCount - 1)
                for tolerance: CGFloat in [-5, 0, 22, .nan] {
                    let edge = layout.radius(forRing: 0) + max(0, tolerance.isNaN ? 0 : tolerance)
                    let near = (-50...50).map { edge + CGFloat($0) * edge.ulp }
                    let far = (1...40).map { innermost + CGFloat($0) * edge / 20 }
                    for distance in near + far {
                        for turn in [0, 0.1, 0.37, 0.5, 0.99] {
                            let point = point(in: layout, distance: distance, turn: turn)
                            let on = layout.hitTest(point, stepCounts: stepCounts, tolerance: tolerance) != nil
                            let outside = layout.stepOutside(point, stepCount: 16, tolerance: tolerance) != nil
                            let place = "side \(side), \(ringCount) rings, tolerance \(tolerance), distance \(distance)"
                            #expect(!(on && outside), "\(place)")
                            // With one ring and no tolerance, a hair inside the ring is already the empty middle.
                            #expect(on || outside || distance < innermost + 1e-6, "\(place)")
                        }
                    }
                }
            }
        }
    }

    // MARK: Unusual input

    @Test func noRings() {
        for count in [0, -3] {
            let layout = CircleLayout(size: CGSize(width: 350, height: 350), ringCount: count)
            #expect(layout.radius(forRing: 0).isFinite)
            #expect(layout.hitTest(CGPoint(x: 175, y: 30), stepCounts: [16]) == nil)
            #expect(layout.stepOutside(CGPoint(x: 175, y: 0), stepCount: 16) == nil)
        }
    }

    @Test func ringNumbersOutOfRangeUseTheNearestRing() {
        #expect(layout.radius(forRing: -1) == layout.radius(forRing: 0))
        #expect(layout.radius(forRing: 4) == layout.radius(forRing: 3))
        #expect(layout.radius(forRing: .max) == layout.radius(forRing: 3))
    }

    /// With no room for a circle everything is at the centre and nothing can be tapped.
    @Test func noRoomForACircle() {
        let layouts = [
            CircleLayout(size: .zero, ringCount: 3),
            CircleLayout(size: CGSize(width: -10, height: 100), ringCount: 3),
            CircleLayout(size: CGSize(width: 40, height: 40), ringCount: 3, outerInset: 24),
            CircleLayout(size: CGSize(width: 40, height: 40), ringCount: 3, outerInset: .infinity),
        ]
        for layout in layouts {
            #expect(layout.center.x.isFinite && layout.center.y.isFinite)
            for ring in 0..<3 {
                #expect(layout.radius(forRing: ring) == 0)
                #expect(layout.point(ring: ring, position: 5, stepCount: 16) == layout.center)
            }
            let nearby = CGPoint(x: layout.center.x + 3, y: layout.center.y)
            #expect(layout.hitTest(nearby, stepCounts: [16, 16, 16]) == nil)
            #expect(layout.stepOutside(CGPoint(x: 500, y: 500), stepCount: 16) == nil)
        }
    }

    @Test func stepCountsOfZeroAndOne() {
        let top = layout.point(ring: 0, position: 0, stepCount: 16)
        for count in [0, -4] {
            #expect(layout.point(ring: 0, position: 3, stepCount: count) == top)
            #expect(layout.hitTest(top, stepCounts: [count, 16, 16, 16]) == nil)
            #expect(layout.stepOutside(CGPoint(x: 350, y: 350), stepCount: count) == nil)
        }
        for turn in [0, 0.3, 0.5, 0.9] {
            let onRing = point(in: layout, distance: layout.radius(forRing: 0), turn: turn)
            let hit = layout.hitTest(onRing, stepCounts: [1])
            #expect(hit?.ring == 0 && hit?.step == 0)
            #expect(layout.stepOutside(point(in: layout, distance: 300, turn: turn), stepCount: 1) == 0)
        }
    }

    /// A ring without a step count can't be edited. The tap must not go to another ring instead.
    @Test func fewerStepCountsThanRings() {
        let onThird = layout.point(ring: 2, position: 4, stepCount: 16)
        #expect(layout.hitTest(onThird, stepCounts: [16, 16]) == nil)
        #expect(layout.hitTest(onThird, stepCounts: []) == nil)
        #expect(layout.hitTest(onThird, stepCounts: [16, 16, 16])?.ring == 2)
    }

    @Test func valuesThatAreNotFinite() {
        let bad: [CGFloat] = [.nan, .infinity, -.infinity]
        for value in bad {
            let layouts = [
                CircleLayout(size: CGSize(width: value, height: 350), ringCount: 4),
                CircleLayout(size: CGSize(width: 350, height: value), ringCount: 4),
                CircleLayout(size: CGSize(width: 350, height: 350), ringCount: 4, outerInset: value),
                CircleLayout(size: CGSize(width: 350, height: 350), ringCount: 4, innerRadiusFraction: value),
            ]
            for layout in layouts {
                #expect(layout.center.x.isFinite && layout.center.y.isFinite)
                for ring in 0..<4 {
                    let point = layout.point(ring: ring, position: 3, stepCount: 16)
                    #expect(layout.radius(forRing: ring).isFinite && layout.radius(forRing: ring) >= 0)
                    #expect(point.x.isFinite && point.y.isFinite)
                }
            }

            #expect(CircleLayout.angle(beatInBar: Double(value), barLength: 4) == 0)
            #expect(CircleLayout.angle(beatInBar: 1, barLength: Double(value)) == 0)
            let top = layout.point(ring: 0, position: 0, stepCount: 16)
            #expect(layout.point(ring: 0, position: Double(value), stepCount: 16) == top)

            for point in [CGPoint(x: value, y: 10), CGPoint(x: 10, y: value), CGPoint(x: value, y: value)] {
                #expect(layout.hitTest(point, stepCounts: fourRings) == nil)
                #expect(layout.stepOutside(point, stepCount: 16) == nil)
            }
            _ = layout.hitTest(top, stepCounts: fourRings, tolerance: value)
            _ = layout.stepOutside(top, stepCount: 16, tolerance: value)
        }
        #expect(CircleLayout.angle(beatInBar: 1, barLength: 0) == 0)
        #expect(CircleLayout.angle(beatInBar: 1, barLength: -4) == 0)
    }

    @Test func extremeNumbersDoNotCrash() {
        let huge = CGFloat.greatestFiniteMagnitude
        let far = CGPoint(x: -huge, y: huge)
        #expect(layout.hitTest(far, stepCounts: fourRings) == nil)
        #expect(layout.stepOutside(far, stepCount: 8) == 5)
        for turn in [0, 0.5, 0.999_999_999_999] {
            _ = layout.stepOutside(point(in: layout, distance: 300, turn: turn), stepCount: .max)
        }
        let large = CircleLayout(size: CGSize(width: huge, height: huge), ringCount: 2)
        let corner = large.point(ring: 0, position: 2, stepCount: 16)
        #expect(corner.x.isFinite && corner.y.isFinite)
        #expect(layout.point(ring: 0, position: .greatestFiniteMagnitude, stepCount: 7).x.isFinite)
    }
}
