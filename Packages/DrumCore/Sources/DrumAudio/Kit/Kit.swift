import DrumCore

/// A named set of drum sounds. It may leave roles out; those are filled from a fallback kit.
public struct Kit: Sendable, Identifiable {
    public let id: String
    public let name: String
    public let samples: [VoiceRole: SampleBuffer]

    public init(id: String, name: String, samples: [VoiceRole: SampleBuffer]) {
        self.id = id
        self.name = name
        self.samples = samples
    }

    public func sample(for role: VoiceRole, fallback: Kit?) -> SampleBuffer? {
        samples[role] ?? fallback?.samples[role]
    }
}

/// A kit laid out for the audio thread: one slot per role, fallbacks already filled in. Build it off the audio thread;
/// reading it never hashes, allocates or locks.
public struct ResolvedKit: Sendable {
    public let sampleRate: Double
    private let slots: [SampleBuffer?]

    /// A sample at another rate than `sampleRate` would play at the wrong pitch, so it counts as missing.
    public init(_ kit: Kit, fallback: Kit?, sampleRate: Double) {
        var slots = [SampleBuffer?](repeating: nil, count: VoiceRole.allCases.count)
        for role in VoiceRole.allCases {
            slots[role.slot] = [kit, fallback].lazy
                .compactMap { $0?.samples[role] }
                .first { $0.sampleRate == sampleRate }
        }
        self.sampleRate = sampleRate
        self.slots = slots
    }

    public func sample(for role: VoiceRole) -> SampleBuffer? {
        slots[role.slot]
    }
}

extension VoiceRole {
    /// Position in a flat per-role array. A `switch`, because looking a role up by its raw value would hash a string.
    var slot: Int {
        switch self {
        case .kick: 0
        case .snare: 1
        case .rim: 2
        case .clap: 3
        case .closedHat: 4
        case .openHat: 5
        case .pedalHat: 6
        case .tomLow: 7
        case .tomMid: 8
        case .tomHigh: 9
        case .ride: 10
        case .crash: 11
        case .cowbell: 12
        case .clave: 13
        case .shaker: 14
        case .click: 15
        }
    }
}
