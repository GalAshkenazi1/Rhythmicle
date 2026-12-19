import DrumCore
import SwiftUI

/// Temporary: plays one preset, until the circle screen has its own transport (Task 17).
struct DebugPlayer: View {
    let engine: EngineController

    var body: some View {
        VStack(spacing: 12) {
            Button {
                if engine.isPlaying { engine.stop() } else { playRock() }
            } label: {
                Label(engine.isPlaying ? "Stop" : "Play Rock preset",
                      systemImage: engine.isPlaying ? "stop.fill" : "play.fill")
                    .frame(minHeight: Theme.hitSize)
                    .foregroundStyle(Theme.ground)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(engine.isPlaying ? "Stop" : "Play Rock preset")

            TimelineView(.periodic(from: .now, by: 0.05)) { _ in
                Text(status)
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("Playback status")
            }
            if let problem = engine.problem {
                Text(problem)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("Playback problem")
            }
        }
        .padding()
    }

    private var status: String {
        let position = engine.currentPosition()
        guard engine.isPlaying else { return "Stopped" }
        guard position.isPlaying, position.barLengthBeats > 0 else { return "Getting ready" }
        // Bars are counted from the start, the count-in included.
        let bar = Int((position.barStartBeat / position.barLengthBeats).rounded()) + 1
        let beat = Int(position.absoluteBeat - position.barStartBeat) + 1
        return "\(position.isCountIn ? "Count-in" : "Playing") · bar \(bar) · beat \(beat)"
    }

    private func playRock() {
        guard let rock = try? PresetLibrary.load().first(where: { $0.id == "rock" }) else { return }
        engine.apply(song: rock.makeSong())
        engine.play()
    }
}
