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
            if trainer.isOn {
                settings(trainer)
                progress
            } else {
                Text("Adds \(trainer.stepBPM.whole) BPM every \(TrainerProgress.loops(trainer.everyLoops))")
                    .font(Theme.Typography.caption())
                    .foregroundStyle(Theme.muted)
            }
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

    private var progress: some View {
        let progress = TrainerProgress(song: model.song, playback: playback)
        return VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: progress.fraction)
                .tint(Theme.color(for: .closedHat))
                .accessibilityHidden(true)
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

/// How far the trainer has come.
struct TrainerProgress {
    /// From 0 at the song's tempo to 1 at the target.
    var fraction: Double
    var caption: String

    static func loops(_ count: Int) -> String { count == 1 ? "1 loop" : "\(count) loops" }

    init(song: Song, playback: Playback) {
        let target = song.tempoTrainer.targetBPM, range = target - song.bpm
        guard range > 0 else {
            (fraction, caption) = (0, "The song is already at \(song.bpm.whole) BPM. Choose a higher one.")
            return
        }
        // The tempo that is played, less the box's own. For showing only: to play by, `BarPlan.bpm` is the exact one.
        let increase = playback.heard.map { $0.bpm - (song.box($0.boxID)?.bpmOverride ?? song.bpm) } ?? 0
        fraction = min(max(increase / range, 0), 1)
        let loops = song.trainerLoopsLeft(increase: increase)
        caption = loops == 0 ? "\(target.whole) reached"
            // The loops since the last step are not known here.
            : "\((song.bpm + increase).whole) now, \(target.whole) in \(playback.heard == nil ? "" : "up to ")\(Self.loops(loops))"
    }
}

private extension Double {
    /// As a tempo is shown: without a fraction.
    var whole: String { formatted(.number.precision(.fractionLength(0)).grouping(.never)) }
}
