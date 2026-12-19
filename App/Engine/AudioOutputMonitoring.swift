/// Where the sound goes.
struct AudioOutput: Equatable, Sendable {
    /// System IDs of the devices in use, usually one.
    var devices: [String]
    /// 0 if there is no output.
    var sampleRate: Double
}

/// What the system can do to playback.
enum AudioEvent: Equatable, Sendable {
    /// The device that was playing is gone: headphones unplugged, Bluetooth switched off.
    case outputLost
    /// Something about the output may be different. Sent generously; the receiver compares.
    case outputMayHaveChanged
    /// Another app or a call has taken over.
    case interruptionBegan(outputLost: Bool)
    case interruptionEnded(shouldResume: Bool)
    /// The system's audio service crashed. Everything audio has to be made anew.
    case servicesReset
}

/// The system's side of playback. The one place that differs between iOS and the Mac.
@MainActor protocol AudioOutputMonitoring: AnyObject {
    var output: AudioOutput { get }
    /// In seconds.
    var latency: (output: Double, ioBuffer: Double) { get }
    var onEvent: ((AudioEvent) -> Void)? { get set }
    /// Call before starting an engine, and again when the option changes.
    func activate(mixWithOthers: Bool) throws
}

/// The owner's rules for what happens to playback (spec §7), kept apart from the engine so that they can be tested.
enum PlaybackRules {
    enum Reaction: Equatable {
        case ignore
        /// Stop, and stay stopped until the user presses play.
        case stop
        /// Make the engine anew and, if it was playing, go on from the start of the current box without a count-in.
        case rebuild
    }

    /// - Parameters:
    ///   - before: The output the running engine was made for.
    ///   - engineRuns: The system stops an engine when its output changes.
    static func reaction(outputLost: Bool, before: AudioOutput, now: AudioOutput, engineRuns: Bool) -> Reaction {
        if outputLost { return .stop }
        return before == now && engineRuns ? .ignore : .rebuild
    }

    /// Whether the output in use has gone. The system also reports devices that nobody was listening to.
    static func isOutputLost(deviceRemoved: Bool, before: [String], now: [String]) -> Bool {
        deviceRemoved && (before.isEmpty || !Set(before).isSubset(of: now))
    }

    static func resumesAfterInterruption(wasPlaying: Bool, outputLost: Bool, systemAllows: Bool) -> Bool {
        wasPlaying && !outputLost && systemAllows
    }
}
