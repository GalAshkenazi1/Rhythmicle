import Foundation

/// The ranges from the spec, shared by clamping and validation.
public enum Limits {
    public static let bpm = 30.0...300.0
    public static let stepCount = 2...32
    public static let maxRings = 8
    public static let maxBoxes = 16
    public static let repeats = 1...16
    public static let countInBars = 0...2
    public static let velocity = 0.05...1.0
    public static let offset = -0.5...(0.5.nextDown)
    public static let swing = 0.5...0.75
    public static let humanize = 0.0...1.0
    public static let trainerStepBPM = 1.0...10.0
    public static let trainerLoops = 1...32
    public static let meterBeats = 1...32
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

public enum ValidationIssue: Codable, Hashable, Sendable {
    /// The song's tempo or a box's override.
    case bpmOutOfRange
    case noBoxes
    case tooManyBoxes
    case noRings(boxID: UUID)
    case tooManyRings(boxID: UUID)
    case stepCountOutOfRange(boxID: UUID)
    case chainReferencesMissingBox(UUID)
    case repeatsOutOfRange
    case countInOutOfRange
    case swingOutOfRange(boxID: UUID)
    case humanizeOutOfRange(boxID: UUID)
    /// Reported even while the trainer is off, because it can be switched on later.
    case tempoTrainerOutOfRange
    case badMeter(boxID: UUID)
}

extension Song {
    /// Everything that makes this song unplayable as it stands; empty for a good song.
    public func validate() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []

        let tempos = [bpm] + boxes.compactMap(\.bpmOverride)
        if !tempos.allSatisfy(Limits.bpm.contains) { issues.append(.bpmOutOfRange) }
        if !Limits.countInBars.contains(countInBars) { issues.append(.countInOutOfRange) }
        if !Limits.trainerStepBPM.contains(tempoTrainer.stepBPM)
            || !Limits.trainerLoops.contains(tempoTrainer.everyLoops)
            || !Limits.bpm.contains(tempoTrainer.targetBPM) {
            issues.append(.tempoTrainerOutOfRange)
        }
        if boxes.isEmpty { issues.append(.noBoxes) }
        if boxes.count > Limits.maxBoxes { issues.append(.tooManyBoxes) }

        for box in boxes {
            if !box.meter.isValid { issues.append(.badMeter(boxID: box.id)) }
            if !Limits.swing.contains(box.feel.swing) { issues.append(.swingOutOfRange(boxID: box.id)) }
            if ![box.feel.humanizeTiming, box.feel.humanizeVelocity].allSatisfy(Limits.humanize.contains) {
                issues.append(.humanizeOutOfRange(boxID: box.id))
            }
            if box.rings.isEmpty { issues.append(.noRings(boxID: box.id)) }
            if box.rings.count > Limits.maxRings { issues.append(.tooManyRings(boxID: box.id)) }
            // Ring clamps its step count, so this only fires if that invariant is ever broken.
            if !box.rings.allSatisfy({ Limits.stepCount.contains($0.stepCount) }) {
                issues.append(.stepCountOutOfRange(boxID: box.id))
            }
        }

        let boxIDs = Set(boxes.map(\.id))
        for entry in chain where !boxIDs.contains(entry.boxID) {
            issues.append(.chainReferencesMissingBox(entry.boxID))
        }
        if !chain.allSatisfy({ Limits.repeats.contains($0.repeats) }) { issues.append(.repeatsOutOfRange) }
        return issues
    }
}
