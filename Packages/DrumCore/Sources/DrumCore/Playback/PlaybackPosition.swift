import Foundation

/// Where playback is at the start of an audio block.
public struct PlaybackPosition: Sendable, Equatable {
    public var isPlaying: Bool
    public var absoluteBeat: Double
    public var barStartBeat: Double
    public var barLengthBeats: Double
    public var bpm: Double
    public var boxID: UUID?
    public var queuedBoxID: UUID?
    public var isCountIn: Bool
    /// When the block goes to the output. It is heard one output latency later: see `heard(at:latency:)`.
    public var hostTimeSeconds: Double
    /// The transport's mode, which changes to jam by itself when a box is queued in chain mode.
    public var mode: PlayMode
    /// The chain entry the bar belongs to, and which of its repeats the bar is, counted from 0. As in `BarPlan`.
    public var chainEntryID: UUID?
    public var repeatIndex: Int
    public var repeatCount: Int
    /// As in `BarPlan`.
    public var trainerIncrease: Double
    /// The bar that ended where this one starts. Nil if playback started with this one.
    public var previousBar: PlayedBar?

    public init(isPlaying: Bool, absoluteBeat: Double, barStartBeat: Double, barLengthBeats: Double, bpm: Double,
                boxID: UUID?, queuedBoxID: UUID?, isCountIn: Bool, hostTimeSeconds: Double, mode: PlayMode,
                chainEntryID: UUID? = nil, repeatIndex: Int = 0, repeatCount: Int = 1, trainerIncrease: Double = 0,
                previousBar: PlayedBar? = nil) {
        self.isPlaying = isPlaying
        self.absoluteBeat = absoluteBeat
        self.barStartBeat = barStartBeat
        self.barLengthBeats = barLengthBeats
        self.bpm = bpm
        self.boxID = boxID
        self.queuedBoxID = queuedBoxID
        self.isCountIn = isCountIn
        self.hostTimeSeconds = hostTimeSeconds
        self.mode = mode
        self.chainEntryID = chainEntryID
        self.repeatIndex = repeatIndex
        self.repeatCount = repeatCount
        self.trainerIncrease = trainerIncrease
        self.previousBar = previousBar
    }

    public static let stopped = PlaybackPosition(
        isPlaying: false, absoluteBeat: 0, barStartBeat: 0, barLengthBeats: 0, bpm: 0, boxID: nil, queuedBoxID: nil,
        isCountIn: false, hostTimeSeconds: 0, mode: .jam)
}

/// What has to be known of a bar to tell where in it one is.
public struct PlayedBar: Sendable, Equatable {
    public var boxID: UUID
    public var startBeat: Double
    public var lengthBeats: Double
    public var bpm: Double
    public var isCountIn: Bool
    /// As in `BarPlan`.
    public var trainerIncrease: Double

    public init(boxID: UUID, startBeat: Double, lengthBeats: Double, bpm: Double, isCountIn: Bool,
                trainerIncrease: Double = 0) {
        self.boxID = boxID
        self.startBeat = startBeat
        self.lengthBeats = lengthBeats
        self.bpm = bpm
        self.isCountIn = isCountIn
        self.trainerIncrease = trainerIncrease
    }
}

/// What reaches the ear at one moment.
public struct HeardPosition: Sendable, Equatable {
    public var boxID: UUID
    /// From 0 up to, but not including, `barLength`.
    public var beatInBar: Double
    /// In beats, always positive.
    public var barLength: Double
    /// Tells one bar from the next. On the same beat line as `PlaybackPosition.barStartBeat`.
    public var barStartBeat: Double
    public var bpm: Double
    public var isCountIn: Bool
    /// How much of `bpm` the tempo trainer has added, as in `BarPlan`.
    public var trainerIncrease: Double

    public init(boxID: UUID, beatInBar: Double, barLength: Double, barStartBeat: Double, bpm: Double,
                isCountIn: Bool, trainerIncrease: Double = 0) {
        self.boxID = boxID
        self.beatInBar = beatInBar
        self.barLength = barLength
        self.barStartBeat = barStartBeat
        self.bpm = bpm
        self.isCountIn = isCountIn
        self.trainerIncrease = trainerIncrease
    }
}

extension PlaybackPosition {
    /// Which bar is heard at a host time, and where in it: just after a bar line that is still the previous bar, with its
    /// own box, length and tempo. Everything that has to match the sound goes by this. Nil while stopped.
    ///
    /// Before the first bar is heard, it waits at its start. The same goes for a latency that reaches back beyond the
    /// previous bar, which is the oldest one known.
    ///
    /// - Parameter latency: Seconds between a block's host time and the moment it is heard.
    public func heard(at hostTimeSeconds: Double, latency: Double) -> HeardPosition? {
        guard isPlaying, let boxID, barLengthBeats > 0, bpm > 0 else { return nil }
        let seconds = hostTimeSeconds - latency - self.hostTimeSeconds
        let beat = absoluteBeat - barStartBeat + seconds * bpm / 60
        if beat < 0, let bar = previousBar, bar.lengthBeats > 0, bar.bpm > 0 {
            // Through seconds, because the two bars can differ in tempo.
            let secondsToBarLine = -beat * 60 / bpm
            return HeardPosition(bar, beatInBar: bar.lengthBeats - secondsToBarLine * bar.bpm / 60)
        }
        let bar = PlayedBar(boxID: boxID, startBeat: barStartBeat, lengthBeats: barLengthBeats, bpm: bpm,
                            isCountIn: isCountIn, trainerIncrease: trainerIncrease)
        return HeardPosition(bar, beatInBar: beat)
    }
}

private extension HeardPosition {
    init(_ bar: PlayedBar, beatInBar: Double) {
        self.init(boxID: bar.boxID, beatInBar: min(max(beatInBar, 0), bar.lengthBeats.nextDown),
                  barLength: bar.lengthBeats, barStartBeat: bar.startBeat, bpm: bar.bpm, isCountIn: bar.isCountIn,
                  trainerIncrease: bar.trainerIncrease)
    }
}
