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

    public init(barIndex: Int, startBeat: Double, boxID: UUID, meter: Meter, bpm: Double, isCountIn: Bool) {
        self.barIndex = barIndex
        self.startBeat = startBeat
        self.boxID = boxID
        self.meter = meter
        self.bpm = bpm
        self.isCountIn = isCountIn
    }

    public var lengthBeats: Double { meter.quarterNotesPerBar }
    public var endBeat: Double { startBeat + lengthBeats }
}
