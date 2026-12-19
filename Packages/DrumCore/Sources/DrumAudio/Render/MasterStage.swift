/// The last step before the sound leaves the app, the same for playback and export. The renderer adds up its voices
/// without a limit; here the sum is brought into ±1.
///
/// Everything is halved. Up to `knee` that is all; above it the curve bends, without a corner, towards 1 and never
/// passes it. Each sample is treated by itself, so the result does not depend on how the sound is cut into blocks.
enum MasterStage {
    static let gain: Float = 0.5
    static let knee: Float = 0.75

    /// Safe on the audio thread.
    static func process(_ samples: UnsafeMutablePointer<Float>, frameCount: Int) {
        for index in 0..<frameCount {
            let sample = samples[index] * gain
            let excess = max(abs(sample) - knee, 0) / (1 - knee)
            // 1 - 1/(1 + x) starts with slope 1, as the straight part ends, and reaches 1 at infinity.
            let bent = knee + (1 - knee) * (1 - 1 / (1 + excess))
            samples[index] = excess > 0 ? (sample < 0 ? -bent : bent) : sample
        }
    }
}
