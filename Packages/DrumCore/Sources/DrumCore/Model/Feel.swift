/// How loosely a box is played.
public struct Feel: Codable, Hashable, Sendable {
    /// 0.50 (straight) to 0.75.
    public var swing: Double
    /// 0–1, where 1 is the largest timing jitter.
    public var humanizeTiming: Double
    /// 0–1, where 1 is the largest velocity jitter.
    public var humanizeVelocity: Double

    public init(swing: Double = 0.5, humanizeTiming: Double = 0.0, humanizeVelocity: Double = 0.0) {
        self.swing = swing
        self.humanizeTiming = humanizeTiming
        self.humanizeVelocity = humanizeVelocity
    }
}
