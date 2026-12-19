import Foundation

/// One bar as it will be played: which box, where it starts on the song's beat line, and how fast.
public struct BarPlan: Equatable, Sendable {
    /// Counts from 0 at the first real bar. Count-in bars are negative (-2, -1).
    public var barIndex: Int
    public var startBeat: Double
    public var boxID: UUID
    public var meter: Meter
    public var bpm: Double
    public var isCountIn: Bool
    /// The chain entry the bar belongs to. Nil in jam mode and for count-in bars.
    public var chainEntryID: UUID?
    /// Which of the entry's repeats this bar is, counted from 0. Outside the chain this is 0 of 1.
    public var repeatIndex: Int
    public var repeatCount: Int
    /// How much of `bpm` the tempo trainer has added, for showing it. More than is heard where the limits cut it short.
    public var trainerIncrease: Double

    public init(barIndex: Int, startBeat: Double, boxID: UUID, meter: Meter, bpm: Double, isCountIn: Bool,
                chainEntryID: UUID? = nil, repeatIndex: Int = 0, repeatCount: Int = 1, trainerIncrease: Double = 0) {
        self.barIndex = barIndex
        self.startBeat = startBeat
        self.boxID = boxID
        self.meter = meter
        self.bpm = bpm
        self.isCountIn = isCountIn
        self.chainEntryID = chainEntryID
        self.repeatIndex = repeatIndex
        self.repeatCount = repeatCount
        self.trainerIncrease = trainerIncrease
    }

    public var lengthBeats: Double { meter.quarterNotesPerBar }
    public var endBeat: Double { startBeat + lengthBeats }
}
