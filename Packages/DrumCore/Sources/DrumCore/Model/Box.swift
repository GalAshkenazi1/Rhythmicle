import Foundation

/// One bar of music: a meter and the rings that play in it, outermost ring first.
public struct Box: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var meter: Meter
    /// Replaces the song's tempo while this box plays.
    public var bpmOverride: Double?
    public var rings: [Ring]
    public var feel: Feel
    /// Background colour as 0xRRGGBB.
    public var tint: UInt32?

    public init(id: UUID = UUID(), name: String, meter: Meter, bpmOverride: Double? = nil, rings: [Ring],
                feel: Feel = Feel(), tint: UInt32? = nil) {
        self.id = id
        self.name = name
        self.meter = meter
        self.bpmOverride = bpmOverride
        self.rings = rings
        self.feel = feel
        self.tint = tint
    }
}
