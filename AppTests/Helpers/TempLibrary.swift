import AVFAudio
import DrumCore
import Foundation
@testable import DrumCircle

/// Folders and settings of its own for one test, removed when it ends.
@MainActor final class TempLibrary {
    nonisolated let root = FileManager.default.temporaryDirectory.appending(path: "library-\(UUID())")
    nonisolated let suite = "test-\(UUID())"
    let engine = FakeEngine()
    var songs: URL { root.appending(path: "Songs") }
    var kits: URL { root.appending(path: "Kits") }
    var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    /// As the app does at each start.
    func launch(song: Song? = nil, timing: Autosave.Timing = .init()) throws -> AppModel {
        let library = Library(songDirectory: songs, kitDirectory: kits, defaults: defaults,
                              presets: try PresetLibrary.load())
        return AppModel(library: library, engine: engine, song: song, saving: timing)
    }

    // MARK: Songs

    func store() throws -> SongStore { try SongStore(directory: songs) }

    func saved(_ id: UUID) -> Song? { try? store().load(id: id) }

    var fileNames: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: songs.path)) ?? []).sorted() }

    /// Nothing can be saved until `repairSongs`: where the folder belongs there is a file.
    nonisolated func breakSongs() throws {
        let folder = root.appending(path: "Songs")
        try FileManager.default.moveItem(at: folder, to: root.appending(path: "Away"))
        try Data().write(to: folder)
    }

    nonisolated func repairSongs() throws {
        let folder = root.appending(path: "Songs")
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: root.appending(path: "Away"), to: folder)
    }

    // MARK: Sounds

    /// A folder with a short sound for each name.
    func sounds(_ names: [String], in folder: String = "Acoustic") throws -> URL {
        let url = root.appending(path: folder)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for name in names { try LaunchOptions.writeTone(to: url.appending(path: name)) }
        return url
    }
}

/// Waits until it holds, at most 5 seconds.
@MainActor func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<250 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}
