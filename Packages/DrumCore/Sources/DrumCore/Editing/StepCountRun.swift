/// Changes a ring's step count in several presses as if it were one change.
///
/// Each change moves the hits to the nearest step. From 16 to 12 by way of 15, 14 and 13 those roundings would add up, and
/// hits that met on the way would be lost. So as long as nothing else has changed the ring, each new count starts from
/// the ring as it was before the first.
public struct StepCountRun: Sendable {
    private var original: Ring?
    private var latest: Ring?

    public init() {}

    public mutating func change(_ ring: Ring, to stepCount: Int) -> Ring {
        let source = ring == latest ? original ?? ring : ring
        var changed = source
        changed.setStepCount(stepCount)
        original = source
        latest = changed
        return changed
    }
}
