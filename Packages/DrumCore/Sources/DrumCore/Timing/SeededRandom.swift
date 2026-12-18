/// SplitMix64: the same seed always gives the same numbers, on every device. Never allocates.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Evenly spread over `-1..<1`.
    public mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53) * 2 - 1
    }
}
