import DrumAudio
import DrumCore
import SwiftUI

@main
struct DrumCircleApp: App {
    private static let options = LaunchOptions(arguments: ProcessInfo.processInfo.arguments)

    @State private var model = Self.makeModel(options)

    var body: some Scene {
        WindowGroup {
            PadRoot(model: model)
                .font(Theme.Typography.body())
                .foregroundStyle(Theme.text)
                .tint(Theme.text)
                .preferredColorScheme(.dark)
                .defaultAppStorage(Self.options.settings)
        }
    }

    private static func makeModel(_ options: LaunchOptions) -> AppModel {
        let engine = EngineController(song: .blank(name: "")) { sampleRate in
            ResolvedKit(SynthKit.make(sampleRate: sampleRate), fallback: nil, sampleRate: sampleRate)
        }
        guard let store = (try? SongStore(directory: options.songDirectory))
            ?? (try? SongStore(directory: LaunchOptions.temporarySongDirectory)) else {
            fatalError("There is nowhere to keep songs, not even temporarily")
        }
        return AppModel(store: store, engine: engine, presets: (try? PresetLibrary.load()) ?? [], song: options.song)
    }
}
