import Foundation

/// One voice's loop, spread evenly over the whole bar.
///
/// However a ring is built or changed, `stepCount` is 2–32 and `hits` are sorted by step, at most one per step, on
/// existing steps, with velocity and offset in range.
public struct Ring: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var voice: VoiceRole
    public private(set) var stepCount: Int
    public private(set) var hits: [Hit]
    public var isMuted = false
    public var isSoloed = false
    public var style: RingStyle

    /// Hits outside the ring are dropped; of several hits on one step the loudest is kept.
    /// A nil `style` means the voice's default.
    public init(id: UUID = UUID(), voice: VoiceRole, stepCount: Int, hits: [Hit] = [], style: RingStyle? = nil) {
        self.id = id
        self.voice = voice
        self.stepCount = stepCount.clamped(to: Limits.stepCount)
        self.hits = Self.normalise(hits, stepCount: self.stepCount)
        self.style = style ?? voice.defaultStyle
    }

    /// Throws if anything would have to be clamped or dropped. Repairing a saved ring would go unnoticed, and the next
    /// save would make the loss permanent.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let stepCount = try values.decode(Int.self, forKey: .stepCount)
        let hits = try values.decode([Hit].self, forKey: .hits)
        guard Limits.stepCount.contains(stepCount) else {
            throw DecodingError.dataCorruptedError(forKey: .stepCount, in: values,
                                                   debugDescription: "A ring cannot have \(stepCount) steps")
        }
        if let problem = Self.problem(in: hits, stepCount: stepCount) {
            throw DecodingError.dataCorruptedError(forKey: .hits, in: values, debugDescription: problem)
        }
        self.init(id: try values.decode(UUID.self, forKey: .id),
                  voice: try values.decode(VoiceRole.self, forKey: .voice),
                  stepCount: stepCount,
                  hits: hits,
                  style: try values.decodeIfPresent(RingStyle.self, forKey: .style))
        isMuted = try values.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
        isSoloed = try values.decodeIfPresent(Bool.self, forKey: .isSoloed) ?? false
    }

    public func hit(at step: Int) -> Hit? {
        hits.first { $0.step == step }
    }

    /// Adds a full-velocity hit, or removes the one already there.
    public mutating func toggle(step: Int) {
        if let index = hits.firstIndex(where: { $0.step == step }) {
            hits.remove(at: index)
        } else {
            upsert(Hit(step: step))
        }
    }

    /// Does nothing on an empty step.
    public mutating func setVelocity(_ v: Double, step: Int) {
        guard var hit = hit(at: step) else { return }
        hit.velocity = v
        upsert(hit)
    }

    /// Inserts the hit, replacing any hit on the same step.
    public mutating func upsert(_ hit: Hit) {
        hits = Self.normalise(hits.filter { $0.step != hit.step } + [hit], stepCount: stepCount)
    }

    /// Moves every hit to the nearest step of the new count. Colliding hits keep the louder one, and micro-timing is
    /// cleared. Setting the current count changes nothing.
    public mutating func setStepCount(_ n: Int) {
        let old = stepCount
        let new = n.clamped(to: Limits.stepCount)
        guard new != old else { return }
        let moved = hits.map { hit in
            Hit(step: Int((Double(hit.step) / Double(old) * Double(new)).rounded()) % new, velocity: hit.velocity)
        }
        stepCount = new
        hits = Self.normalise(moved, stepCount: new)
    }

    /// What `normalise` would have to repair, or nil if the hits can be kept as they are.
    private static func problem(in hits: [Hit], stepCount: Int) -> String? {
        var steps: Set<Int> = []
        for hit in hits {
            guard (0..<stepCount).contains(hit.step) else { return "Step \(hit.step) is outside the ring" }
            guard steps.insert(hit.step).inserted else { return "Step \(hit.step) has more than one hit" }
            guard Limits.velocity.contains(hit.velocity) else {
                return "Velocity \(hit.velocity) on step \(hit.step) is out of range"
            }
            guard Limits.offset.contains(hit.offset) else {
                return "Offset \(hit.offset) on step \(hit.step) is out of range"
            }
        }
        return nil
    }

    private static func normalise(_ hits: [Hit], stepCount: Int) -> [Hit] {
        var byStep: [Int: Hit] = [:]
        for hit in hits.map(\.normalised) where (0..<stepCount).contains(hit.step) {
            if let kept = byStep[hit.step], kept.velocity >= hit.velocity { continue }
            byStep[hit.step] = hit
        }
        return byStep.values.sorted { $0.step < $1.step }
    }
}
