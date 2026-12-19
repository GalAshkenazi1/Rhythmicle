import DrumCore

/// Remembers which hits of the current bar have sounded. After an edit that moves hits later in the bar (more swing, say)
/// a hit would otherwise be heard twice. Runs on the render thread; all memory is allocated in `init`.
struct PlayedHits: ~Copyable {
    /// Far more than a valid box has. Hits of rings beyond it are not remembered.
    private static let maxRings = 64

    /// One bit per step for each ring.
    private var steps: UnsafeMutablePointer<UInt32>
    private var spare: UnsafeMutablePointer<UInt32>

    init() {
        steps = .allocate(capacity: Self.maxRings)
        spare = .allocate(capacity: Self.maxRings)
        steps.initialize(repeating: 0, count: Self.maxRings)
        spare.initialize(repeating: 0, count: Self.maxRings)
    }

    deinit {
        steps.deallocate()
        spare.deallocate()
    }

    mutating func removeAll() {
        steps.update(repeating: 0, count: Self.maxRings)
    }

    /// Returns false if the hit was in already. Count-in clicks belong to no ring and are always new.
    mutating func insert(_ event: ScheduledEvent) -> Bool {
        guard (0..<Self.maxRings).contains(event.ringIndex), (0..<32).contains(event.step) else { return true }
        let bit = UInt32(1) << UInt32(event.step)
        guard steps[event.ringIndex] & bit == 0 else { return false }
        steps[event.ringIndex] |= bit
        return true
    }

    /// Carries the memory over to the edited box. Rings are recognised by their id, wherever they have moved. No two
    /// should share one, but if they do, they are told apart by their order.
    mutating func move(from old: Box, to new: Box) {
        spare.update(repeating: 0, count: Self.maxRings)
        for index in 0..<min(new.rings.count, Self.maxRings) {
            guard let oldIndex = Self.index(in: old, ofRing: index, in: new), oldIndex < Self.maxRings else { continue }
            spare[index] = Self.converted(steps[oldIndex], from: old.rings[oldIndex],
                                          stepCount: new.rings[index].stepCount)
        }
        swap(&steps, &spare)
    }

    private static func index(in old: Box, ofRing index: Int, in new: Box) -> Int? {
        let id = new.rings[index].id
        var twinsBefore = 0
        for other in 0..<index where new.rings[other].id == id { twinsBefore += 1 }
        for oldIndex in old.rings.indices where old.rings[oldIndex].id == id {
            if twinsBefore == 0 { return oldIndex }
            twinsBefore -= 1
        }
        return nil
    }

    /// Follows `Ring.setStepCount`. Where a played and an unplayed hit end up on one step, that step may still play.
    private static func converted(_ played: UInt32, from ring: Ring, stepCount: Int) -> UInt32 {
        guard ring.stepCount != stepCount else { return played }
        func moved(_ step: Int) -> UInt32 {
            let step = Int((Double(step) / Double(ring.stepCount) * Double(stepCount)).rounded()) % stepCount
            return 1 << UInt32(step)
        }
        var result: UInt32 = 0
        for step in 0..<ring.stepCount where played & (1 << UInt32(step)) != 0 { result |= moved(step) }
        for hit in ring.hits where played & (1 << UInt32(hit.step)) == 0 { result &= ~moved(hit.step) }
        return result
    }
}
