/// One drum hit on a step of a ring. A `Ring` clamps the values of every hit it stores.
public struct Hit: Codable, Hashable, Sendable {
    public var step: Int
    /// 0.05–1.0.
    public var velocity: Double
    /// Micro-timing as a fraction of a step, from -0.5 up to but not including 0.5.
    public var offset: Double

    public init(step: Int, velocity: Double = 1.0, offset: Double = 0) {
        self.step = step
        self.velocity = velocity
        self.offset = offset
    }

    /// The same hit with velocity and offset in range; values that are not numbers become the defaults.
    var normalised: Hit {
        Hit(step: step,
            velocity: velocity.isNaN ? 1 : velocity.clamped(to: Limits.velocity),
            offset: offset.isNaN ? 0 : offset.clamped(to: Limits.offset))
    }
}
