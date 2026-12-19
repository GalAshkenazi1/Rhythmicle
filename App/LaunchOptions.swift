import DrumCore
import Foundation

/// What the app starts with. UI tests pass arguments that begin with `-uitest`, and then neither the user's songs nor his
/// settings are touched.
struct LaunchOptions {
    /// Nil for the usual start.
    var song: Song?
    var songDirectory = URL.applicationSupportDirectory.appending(path: "Songs")
    var settings = UserDefaults.standard

    static let temporarySongDirectory = URL.temporaryDirectory.appending(path: "Songs")

    /// - Parameter arguments: With `-uitest-keep` a test finds what its last launch left. Otherwise it starts with nothing.
    init(arguments: [String]) {
        guard arguments.contains(where: { $0.hasPrefix("-uitest") }) else { return }
        let suite = "uitest"
        songDirectory = Self.temporarySongDirectory
        settings = UserDefaults(suiteName: suite) ?? .standard
        if !arguments.contains("-uitest-keep") {
            try? FileManager.default.removeItem(at: songDirectory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        if arguments.contains("-uitest-blank-song") { song = .blank(name: "New song") }
        #if DEBUG
        if arguments.contains("-uitest-full-song") { song = .full }
        #endif
    }
}

#if DEBUG
private extension Song {
    /// As much as the circle ever has to show: 8 rings of 32 steps, in four boxes.
    static var full: Song {
        let voices: [(VoiceRole, [Int])] = [
            (.kick, [0, 10, 20]), (.snare, [8, 15, 24, 30]), (.clap, [4, 12, 22]), (.tomLow, [6, 14, 23]),
            (.closedHat, Array(0..<32)), (.shaker, Array(stride(from: 0, to: 32, by: 2))),
            (.clave, Array(stride(from: 0, to: 32, by: 2))), (.ride, Array(stride(from: 0, to: 32, by: 2))),
        ]
        let rings = voices.map { voice, steps in
            Ring(voice: voice, stepCount: 32,
                 hits: steps.enumerated().map { Hit(step: $1, velocity: $0 % 4 == 2 ? 0.05 : $0 % 4 == 3 ? 0.6 : 1) })
        }
        let box = Box(name: "A", meter: Meter(4, 4), rings: rings, tint: 0x3A1020)
        var song = Song(name: "Eight rings", bpm: 120, boxes: [box], chain: [ChainEntry(boxID: box.id, repeats: 1)])
        for _ in 0..<3 { song.addBox(duplicating: song.boxes.last?.id) }
        for index in 1..<4 { while song.boxes[index].rings.count > 4 - index + 1 {
            song.removeRing(at: song.boxes[index].rings.count - 1, boxID: song.boxes[index].id)
        } }
        return song
    }
}
#endif
