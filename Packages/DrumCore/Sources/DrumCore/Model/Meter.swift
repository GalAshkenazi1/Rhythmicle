/// A time signature. Any numbers can be stored; `Song.validate()` reports the ones outside the supported range.
public struct Meter: Codable, Hashable, Sendable, CustomStringConvertible {
    public var beats: Int
    public var unit: Int

    public init(_ beats: Int, _ unit: Int) {
        self.beats = beats
        self.unit = unit
    }

    /// Parses "7/8". Returns nil unless the result is a supported meter.
    public init?(string: String) {
        let parts = string.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let beats = Int(parts[0]), let unit = Int(parts[1]) else { return nil }
        self.init(beats, unit)
        guard isValid else { return nil }
    }

    /// Bar length in quarter notes.
    public var quarterNotesPerBar: Double { Double(beats) * 4 / Double(unit) }

    public var description: String { "\(beats)/\(unit)" }

    /// Called on the audio render path, so the units are not kept in a `Set`, which would be allocated on first use.
    var isValid: Bool {
        switch unit {
        case 2, 4, 8, 16: Limits.meterBeats.contains(beats)
        default: false
        }
    }
}
