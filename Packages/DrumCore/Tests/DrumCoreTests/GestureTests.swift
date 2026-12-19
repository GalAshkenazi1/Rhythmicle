import DrumCore
import Testing

@Suite struct GestureTests {
    @Test func dragUpIsLouder() {
        let drag = VelocityDrag(start: 0.5)
        #expect(abs(drag.velocity(verticalTravel: -40) - 0.7) < 1e-9)
        #expect(abs(drag.velocity(verticalTravel: 40) - 0.3) < 1e-9)
        #expect(drag.velocity(verticalTravel: 0) == 0.5)
    }

    @Test func velocityStaysInRange() {
        let drag = VelocityDrag(start: 0.5)
        #expect(drag.velocity(verticalTravel: -1_000) == 1)
        #expect(drag.velocity(verticalTravel: 1_000) == 0.05)
        #expect(drag.velocity(verticalTravel: .nan) == 0.5)
    }

    @Test func dragChangesTheTempoInWholeSteps() {
        let drag = TempoDrag(start: 110)
        #expect(drag.bpm(horizontalTravel: 5) == 110)
        #expect(drag.bpm(horizontalTravel: 6) == 111)
        #expect(drag.bpm(horizontalTravel: -13) == 108)
        #expect(drag.bpm(horizontalTravel: 5_000) == 300)
        #expect(drag.bpm(horizontalTravel: -5_000) == 30)
        #expect(drag.bpm(horizontalTravel: .infinity) == 110)
    }
}

/// Going through many step counts with the − and + buttons.
@Suite struct StepCountRunTests {
    private func ring(_ steps: Int, _ hits: [Int]) -> Ring {
        Ring(voice: .snare, stepCount: steps, hits: hits.map { Hit(step: $0, velocity: 0.5, offset: 0.1) })
    }

    @Test func manyStepsLandWhereOneChangeWould() {
        var run = StepCountRun(), current = ring(16, [4, 12])
        for count in stride(from: 15, through: 12, by: -1) { current = run.change(current, to: count) }
        #expect(current.hits.map(\.step) == [3, 9])
    }

    @Test func thereAndBackLosesNothing() {
        let before = ring(16, Array(0..<16))
        var run = StepCountRun(), current = before
        for count in [15, 14, 8, 2, 9, 16] { current = run.change(current, to: count) }
        #expect(current == before)
    }

    @Test func anEditInBetweenIsKept() {
        var run = StepCountRun()
        var current = run.change(ring(16, [0, 1]), to: 8)
        current.toggle(step: 5)
        #expect(run.change(current, to: 16).hits.map(\.step) == [0, 2, 10])
    }
}
