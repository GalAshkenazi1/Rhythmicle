import DrumCore
@testable import DrumAudio

/// Kits whose output is easy to reason about: every hit is a single 1.0, so a render shows exactly where hits landed.
enum ImpulseKit {
    static func make(sampleRate: Double) -> Kit {
        let impulse = SampleBuffer(frames: [1], sampleRate: sampleRate)
        return Kit(id: "impulse", name: "Impulse",
                   samples: Dictionary(uniqueKeysWithValues: VoiceRole.allCases.map { ($0, impulse) }))
    }

    /// The impulse kit, with `role` holding a constant `value` for `seconds` instead.
    static func long(role: VoiceRole, value: Float, seconds: Double, sampleRate: Double = 48_000) -> Kit {
        var samples = make(sampleRate: sampleRate).samples
        samples[role] = SampleBuffer(frames: Array(repeating: value, count: Int((seconds * sampleRate).rounded())),
                                     sampleRate: sampleRate)
        return Kit(id: "long", name: "Long", samples: samples)
    }
}
