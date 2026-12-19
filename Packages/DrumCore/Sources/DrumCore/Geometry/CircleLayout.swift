import CoreGraphics

/// Where rings and steps lie in a view, and which step a tap means. Everything that draws or taps a circle uses it, so
/// that what is drawn and what is tapped always agree.
///
/// Any input is safe: results are always finite. A view without room for a circle puts everything at the centre and has
/// nothing to tap.
public struct CircleLayout: Sendable {
    public let center: CGPoint

    private let ringCount: Int
    private let outerRadius: CGFloat
    /// Distance between two neighbouring rings.
    private let ringGap: CGFloat

    /// - Parameters:
    ///   - outerInset: space between the outermost ring and the view's nearest edge. By default a sixth of half the
    ///     shorter side, which leaves room for the ticks, the comet and taps outside the ring.
    ///   - innerRadiusFraction: the innermost ring's smallest radius, as a fraction of the outermost ring's.
    public init(size: CGSize, ringCount: Int, outerInset: CGFloat? = nil, innerRadiusFraction: CGFloat = 0.28) {
        let width = size.width.isFinite ? max(0, size.width) : 0
        let height = size.height.isFinite ? max(0, size.height) : 0
        let shorterSide = min(width, height)
        let defaultInset = shorterSide / 12
        let inset = outerInset.map { $0.isNaN ? defaultInset : max(0, $0) } ?? defaultInset
        let innerFraction = innerRadiusFraction.isNaN ? 0.28 : innerRadiusFraction.clamped(to: 0...1)

        center = CGPoint(x: width / 2, y: height / 2)
        self.ringCount = max(0, ringCount)
        outerRadius = max(0, shorterSide / 2 - inset)
        // At most 0.24, so that two or three rings stay close together.
        ringGap = ringCount > 1 ? outerRadius * min(0.24, (1 - innerFraction) / CGFloat(ringCount - 1)) : 0
    }

    /// Ring 0 is the outermost. A number out of range gives the nearest ring's radius.
    public func radius(forRing index: Int) -> CGFloat {
        let ring = index.clamped(to: 0...max(0, ringCount - 1))
        return max(0, outerRadius - CGFloat(ring) * ringGap)
    }

    /// `position` is in steps and need not be whole; outside `0..<stepCount` it wraps round.
    public func point(ring: Int, position: Double, stepCount: Int) -> CGPoint {
        let angle = Self.angle(beatInBar: position, barLength: Double(stepCount))
        let radius = radius(forRing: ring)
        return CGPoint(x: center.x + radius * CGFloat(sin(angle)), y: center.y - radius * CGFloat(cos(angle)))
    }

    /// The nearest ring and its nearest step, for a tap from `tolerance` inside the innermost ring to `tolerance`
    /// outside the outermost. Between rings there is no dead space. `nil` if that ring has no step count.
    public func hitTest(_ p: CGPoint, stepCounts: [Int], tolerance: CGFloat = 22) -> (ring: Int, step: Int)? {
        // The centre itself has no direction, so no step.
        guard let distance = distance(to: p), distance > 0,
              distance <= outerLimit(tolerance: tolerance),
              distance >= radius(forRing: ringCount - 1) - Self.usable(tolerance),
              let ring = nearestRing(at: distance),
              stepCounts.indices.contains(ring),
              let step = step(at: p, stepCount: stepCounts[ring])
        else { return nil }
        return (ring, step)
    }

    /// For a tap outside the outermost ring: the step of a ring with that many steps at the tap's angle, else nil.
    /// Starts exactly where `hitTest` stops and has no outer limit.
    public func stepOutside(_ p: CGPoint, stepCount: Int, tolerance: CGFloat = 22) -> Int? {
        guard let distance = distance(to: p), distance > outerLimit(tolerance: tolerance) else { return nil }
        return step(at: p, stepCount: stepCount)
    }

    /// In radians, 0 at 12 o'clock and growing clockwise, always in `0..<2π`. A bar without a positive length puts
    /// everything at 12 o'clock.
    public static func angle(beatInBar: Double, barLength: Double) -> Double {
        guard beatInBar.isFinite, barLength.isFinite, barLength > 0 else { return 0 }
        var beat = beatInBar.truncatingRemainder(dividingBy: barLength)
        if beat < 0 { beat += barLength }
        // Adding the bar to a tiny negative beat can round up to the bar length itself, which is 12 o'clock.
        return beat < barLength ? beat / barLength * 2 * .pi : 0
    }

    /// `nil` if there is nothing to tap: no circle, or not a real point.
    private func distance(to p: CGPoint) -> CGFloat? {
        guard ringCount > 0, outerRadius > 0, p.x.isFinite, p.y.isFinite else { return nil }
        return hypot(p.x - center.x, p.y - center.y)
    }

    private func nearestRing(at distance: CGFloat) -> Int? {
        (0..<ringCount).min { abs(radius(forRing: $0) - distance) < abs(radius(forRing: $1) - distance) }
    }

    /// The one boundary between `hitTest` and `stepOutside`.
    private func outerLimit(tolerance: CGFloat) -> CGFloat {
        outerRadius + Self.usable(tolerance)
    }

    private static func usable(_ tolerance: CGFloat) -> CGFloat {
        tolerance.isNaN ? 0 : max(0, tolerance)
    }

    private func step(at p: CGPoint, stepCount: Int) -> Int? {
        guard stepCount > 0 else { return nil }
        var turn = Double(atan2(p.x - center.x, center.y - p.y)) / (2 * .pi)
        if turn < 0 { turn += 1 }
        // Just before 12 o'clock this rounds up to the step count, which is step 0.
        return Int(exactly: (turn * Double(stepCount)).rounded()).map { $0 % stepCount }
    }
}
