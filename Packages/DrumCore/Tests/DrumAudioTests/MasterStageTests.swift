import Testing
@testable import DrumAudio

@Suite struct MasterStageTests {
    private func processed(_ input: [Float]) -> [Float] {
        var samples = input
        MasterStage.process(&samples, frameCount: samples.count)
        return samples
    }

    @Test func quietMaterialIsOnlyHalved() {
        let input: [Float] = [0, 0.001, -0.2, 1, -1, 1.5, -1.5]
        #expect(processed(input) == input.map { $0 / 2 })
    }

    @Test func outputNeverExceedsOne() {
        let huge: [Float] = [1.6, 2.1, 10, 128, 1e9, .greatestFiniteMagnitude, .infinity]
        for sample in processed(huge + huge.map { -$0 }) { #expect(abs(sample) <= 1) }
        #expect(processed([.infinity, -.infinity]) == [1, -1])
    }

    /// No step at the knee, louder stays louder, and both halves of the wave are treated alike.
    @Test func curveIsSmoothAndSymmetric() {
        let input = (0...8_000).map { Float($0) / 1_000 }
        let output = processed(input)
        for (a, b) in zip(output, output.dropFirst()) { #expect(b > a && b - a < 0.000_51) }
        #expect(processed(input.map { -$0 }) == output.map { -$0 })
    }
}
