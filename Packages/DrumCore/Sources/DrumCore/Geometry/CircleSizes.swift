import CoreGraphics

/// How large the parts of a circle are, as docs/design/visual-system.md gives them.
public struct CircleSizes: Sendable {
    /// Of the outermost ring.
    public let radius: CGFloat
    /// Between two rings; for a single ring what it would be with a second one.
    public let gap: CGFloat
    private let layout: CircleLayout

    public init(layout: CircleLayout, ringCount: Int) {
        self.layout = layout
        radius = layout.radius(forRing: 0)
        gap = ringCount > 1 ? radius - layout.radius(forRing: 1) : radius * 0.24
    }

    public func hitRadius(ring: Int, stepCount: Int, style: RingStyle) -> CGFloat {
        max(3, min((style == .shape ? 0.15 : 0.10) * gap, 0.3 * arc(ring: ring, stepCount: stepCount)))
    }

    public func thumbnailDotRadius(ring: Int, stepCount: Int) -> CGFloat {
        max(0.75, min(0.075 * radius, 0.35 * min(gap, arc(ring: ring, stepCount: stepCount))))
    }

    /// Brighter is louder. The lower limit keeps the quietest hit apart from an empty step.
    public static func hitOpacity(velocity: Double) -> Double {
        max(0.45, 0.35 + 0.65 * velocity)
    }

    /// Distance between two steps along the ring.
    private func arc(ring: Int, stepCount: Int) -> CGFloat {
        2 * .pi * layout.radius(forRing: ring) / CGFloat(max(1, stepCount))
    }
}

extension Meter {
    /// Ticks round the outside: one per sixteenth note, every `perBeat`-th of them on a beat. In long bars only the beats.
    public var bezelTicks: (count: Int, perBeat: Int) {
        guard isValid else { return (0, 1) }
        let perBeat = 16 / unit
        return beats * perBeat <= 64 ? (beats * perBeat, perBeat) : (beats, 1)
    }
}
