import DrumCore
import Testing

@Suite struct LatencyModelTests {
    @Test func latenciesAddUp() {
        let model = LatencyModel(outputLatency: 0.012, ioBufferDuration: 0.005, userOffset: -0.003)
        #expect(abs(model.total - 0.014) < 1e-12)
        #expect(LatencyModel().total == 0)
    }
}
