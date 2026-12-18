/// One mono drum sound, held in memory.
public struct SampleBuffer: Sendable, Equatable {
    public let frames: [Float]
    public let sampleRate: Double

    public init(frames: [Float], sampleRate: Double) {
        self.frames = frames
        self.sampleRate = sampleRate
    }
}
