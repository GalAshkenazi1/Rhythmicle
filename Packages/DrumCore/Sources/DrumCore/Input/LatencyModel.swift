/// How long after a block's host time it is heard. The only place where latencies are added up.
public struct LatencyModel: Sendable, Equatable {
    /// All in seconds.
    public var outputLatency: Double
    public var ioBufferDuration: Double
    /// The user's own correction, which may be negative.
    public var userOffset: Double

    public init(outputLatency: Double = 0, ioBufferDuration: Double = 0, userOffset: Double = 0) {
        self.outputLatency = outputLatency
        self.ioBufferDuration = ioBufferDuration
        self.userOffset = userOffset
    }

    public var total: Double { outputLatency + ioBufferDuration + userOffset }
}
