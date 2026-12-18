public enum Loudness {
    /// Squared, so that even steps in velocity sound closer to even steps in loudness.
    public static func gain(velocity: Double) -> Float {
        Float(velocity * velocity)
    }
}
