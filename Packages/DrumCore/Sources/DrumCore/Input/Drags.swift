import CoreGraphics

/// Dragging a hit up makes it louder. The travel counts from where the drag began.
public struct VelocityDrag: Sendable, Equatable {
    private static let perPoint = 0.005
    private let start: Double

    public init(start: Double) {
        self.start = start
    }

    /// - Parameter verticalTravel: In points, growing downwards.
    public func velocity(verticalTravel: CGFloat) -> Double {
        guard verticalTravel.isFinite else { return start }
        return (start - Self.perPoint * Double(verticalTravel)).clamped(to: Limits.velocity)
    }
}

/// Dragging the tempo to the right makes it faster, one BPM at a time.
public struct TempoDrag: Sendable, Equatable {
    private static let pointsPerBPM = 6.0
    private let start: Double

    public init(start: Double) {
        self.start = start
    }

    public func bpm(horizontalTravel: CGFloat) -> Double {
        guard horizontalTravel.isFinite else { return start }
        return (start + (Double(horizontalTravel) / Self.pointsPerBPM).rounded(.towardZero)).clamped(to: Limits.bpm)
    }
}
