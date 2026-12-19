import DrumCore
import SwiftUI

/// Makes the song faster while it loops. Closed to one line while it is off.
struct TempoTrainerCard: View {
    let model: AppModel
    let playback: Playback

    @State private var isChoosingTarget = false

    var body: some View {
        let trainer = model.song.tempoTrainer
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding { trainer.isOn } set: { model.setTrainer(isOn: $0) }) { Text("Tempo trainer").bold() }
                .toggleStyle(CheckToggleStyle())
            if trainer.isOn { settings(trainer) }
            progress(isOn: trainer.isOn)
        }
        .padding([.horizontal, .bottom], 16)
        .padding(.top, 8)
        .modifier(PanelStyle())
        .sheet(isPresented: $isChoosingTarget) {
            TrainerTargetSheet(model: model).presentationBackground(Theme.panel)
        }
    }

    private func settings(_ trainer: TempoTrainer) -> some View {
        VStack(spacing: 0) {
            StepperRow(title: "Add", value: "\(trainer.stepBPM.whole) BPM",
                       canDecrease: trainer.stepBPM > Limits.trainerStepBPM.lowerBound,
                       canIncrease: trainer.stepBPM < Limits.trainerStepBPM.upperBound) { step in
                model.editTrainer { $0.stepBPM = $0.stepBPM.rounded() + Double(step) }
            }
            StepperRow(title: "Every", value: TrainerProgress.loops(trainer.everyLoops),
                       canDecrease: trainer.everyLoops > Limits.trainerLoops.lowerBound,
                       canIncrease: trainer.everyLoops < Limits.trainerLoops.upperBound) { step in
                model.editTrainer { $0.everyLoops += step }
            }
            StepperRow(title: "Stop at", value: "\(trainer.targetBPM.whole) BPM",
                       canDecrease: trainer.targetBPM > model.song.trainerTargets.lowerBound,
                       canIncrease: trainer.targetBPM < model.song.trainerTargets.upperBound,
                       open: { isChoosingTarget = true }) { step in
                model.changeTrainerTarget(by: Double(step))
            }
        }
    }

    private func progress(isOn: Bool) -> some View {
        let progress = TrainerProgress(song: model.song, playback: playback)
        return VStack(alignment: .leading, spacing: 8) {
            if isOn {
                ProgressView(value: progress.fraction)
                    .tint(Theme.color(for: .closedHat))
                    .accessibilityHidden(true)
            }
            Text(progress.caption)
                .font(Theme.Typography.caption())
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("Trainer progress")
        }
    }
}

private struct TrainerTargetSheet: View {
    let model: AppModel

    var body: some View {
        let targets = model.song.trainerTargets
        SheetFrame(title: "Stop at") {
            Picker("BPM", selection: Binding { Int(max(model.song.tempoTrainer.targetBPM.rounded(), targets.lowerBound)) } set: { bpm in
                model.editTrainer { $0.targetBPM = Double(bpm) }
            }) {
                ForEach(Int(targets.lowerBound)...Int(targets.upperBound), id: \.self) { Text("\($0)").tag($0) }
            }
            .numberWheel()
        }
    }
}

/// How far the trainer has come, and the tempo that is played.
struct TrainerProgress {
    /// From 0 at the song's tempo to 1 at the target.
    var fraction: Double
    var caption: String

    static func loops(_ count: Int) -> String { count == 1 ? "1 loop" : "\(count) loops" }

    init(song: Song, playback: Playback) {
        let trainer = song.tempoTrainer, target = trainer.targetBPM, range = target - song.bpm
        let heard = playback.heard, increase = heard?.trainerIncrease ?? 0
        fraction = range > 0 ? min(max(increase / range, 0), 1) : increase > 0 ? 1 : 0
        caption = Self.caption(song: song, heard: heard, increase: increase)
    }

    private static func caption(song: Song, heard: HeardPosition?, increase: Double) -> String {
        let trainer = song.tempoTrainer, target = trainer.targetBPM
        // What the next bar comes to. Only for comparing: the exact tempo of a bar is never worked out (spec §6).
        let next = song.bpm + increase, isAtTarget = abs(next - target) < 0.001
        let now = "\((heard?.bpm ?? song.bpm).whole) now"

        // Playback keeps what was added until it stops, also when the trainer is switched off or the song made faster.
        if increase > 0, !trainer.isOn || (next > target && !isAtTarget) { return "\(now), until you stop" }
        guard trainer.isOn else { return "Adds \(trainer.stepBPM.whole) BPM every \(loops(trainer.everyLoops))" }
        guard target > song.bpm else {
            return "The song is already at \(song.bpm.whole) BPM"
                + (song.bpm < Limits.bpm.upperBound ? ". Choose a higher one." : ", as fast as it gets.")
        }
        if let heard, let box = song.box(heard.boxID), box.bpmOverride != nil {
            return "\(now), because box \(box.name) has its own tempo"
        }
        if isAtTarget {
            // An edit only counts from the next bar line.
            return heard.map { abs($0.bpm - target) < 0.001 } ?? true ? "\(target.whole) reached"
                : "\(now), \(target.whole) from the next bar"
        }
        // The loops since the last step are not known here.
        let left = loops(song.trainerLoopsLeft(increase: increase))
        return "\(now), \(target.whole) in \(heard == nil ? "" : "up to ")\(left)"
    }
}

private extension Double {
    /// As a tempo is shown: without a fraction.
    var whole: String { formatted(.number.precision(.fractionLength(0)).grouping(.never)) }
}
