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
    /// The same, from the system's news about devices. If its reason shows that nothing was lost, such as a new device,
    /// `explained` is where the sound went when the system sent it. Any other device may still turn out to be a fallback
    /// after a loss.
    case routeChanged(explained: [String]?)
    /// Another app or a call has taken over.
    case interruptionBegan(outputLost: Bool)
    /// - Parameter stayedInFront: Whether the app was never in the background since the interruption began.
    case interruptionEnded(shouldResume: Bool, stayedInFront: Bool)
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
    /// Call when there is nothing to hear any more, so that an app that was interrupted can go on.
    func deactivate()
}

/// The owner's rules for what happens to playback (spec §7), kept apart from the engine so that they can be tested.
/// Losing the output is not in here: that always stops at once, and for good.
enum PlaybackRules {
    enum EngineState: Equatable {
        case running
        /// Switched off by the app, because there is nothing to hear.
        case idle
        case stoppedBySystem
    }

    enum Reaction: Equatable {
        case ignore
        /// Drop the engine. The next play makes a new one.
        case discard
        /// Make the engine anew and go on from the start of the current box without a count-in.
        case rebuild
    }

    /// - Parameter before: The output the engine was made for.
    static func reaction(before: AudioOutput, now: AudioOutput, engine: EngineState, isPlaying: Bool) -> Reaction {
        if before == now, engine != .stoppedBySystem { return .ignore }
        return isPlaying ? .rebuild : .discard
    }

    /// One change brings several notifications, in any order, and that the old device was lost may come last. So the
    /// beat only goes on when there has been no news for this long.
    static func patience(deviceChanged: Bool, isExplained: Bool) -> Duration {
        deviceChanged && !isExplained ? .milliseconds(1_500) : .milliseconds(200)
    }

    /// Whether the output in use has gone. The system also reports devices that nobody was listening to.
    static func isOutputLost(deviceRemoved: Bool, before: [String], now: [String]) -> Bool {
        deviceRemoved && (before.isEmpty || !Set(before).isSubset(of: now))
    }

    /// The end of an interruption may only be reported when the user opens the app again, long afterwards. A beat that
    /// then starts by itself is a nasty surprise. While the app stays in front that cannot happen.
    static func resumesAfterInterruption(wasPlaying: Bool, outputLost: Bool, systemAllows: Bool, lasted: Duration,
                                         stayedInFront: Bool) -> Bool {
        wasPlaying && !outputLost && systemAllows && (stayedInFront || lasted <= .seconds(300))
    }
}
