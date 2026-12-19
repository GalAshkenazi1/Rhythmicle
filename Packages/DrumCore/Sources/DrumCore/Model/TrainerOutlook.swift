/// What the tempo trainer is going to do, for showing it and for offering settings that make sense. How it plays is up to
/// `Transport`.
extension Song {
    /// The targets worth offering. The trainer only ever raises the tempo, so one below the song's does nothing.
    public var trainerTargets: ClosedRange<Double> {
        bpm.rounded(.up).clamped(to: Limits.bpm)...Limits.bpm.upperBound
    }

    /// The loops from here to the target, counted from the moment the trainer had added `increase`. 0 if it is reached.
    public func trainerLoopsLeft(increase: Double = 0) -> Int {
        let steps = (tempoTrainer.targetBPM - bpm - increase) / max(tempoTrainer.stepBPM, Limits.trainerStepBPM.lowerBound)
        // Rounding errors must not cost a step.
        return max(0, Int((steps - 1e-9).rounded(.up))) * tempoTrainer.everyLoops
    }
}
