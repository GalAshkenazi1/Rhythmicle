import DrumAudio
import DrumCore
import SwiftUI

@main
struct DrumCircleApp: App {
    @State private var engine = EngineController(song: .blank(name: "New song")) { sampleRate in
        ResolvedKit(SynthKit.make(sampleRate: sampleRate), fallback: nil, sampleRate: sampleRate)
    }

    var body: some Scene {
        WindowGroup {
            PadRoot(engine: engine)
                .font(Theme.Typography.body())
                .foregroundStyle(Theme.text)
                .tint(Theme.text)
                .preferredColorScheme(.dark)
        }
    }
}
