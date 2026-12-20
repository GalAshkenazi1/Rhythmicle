import DrumAudio
import DrumCore
import Foundation
import Observation

/// What there is besides the open song: all songs on disk, the presets, the kits and the settings.
@MainActor @Observable final class Library {
    static let lastSongKey = "lastSongID"

    let presets: [Preset]
    /// Newest first, as `SongStore.list` gives them.
    private(set) var songs: [SongSummary] = []
    /// Why the folder for the songs cannot be used, for the user.
    private(set) var folderProblem: String?
    /// The built-in kit first.
    private(set) var kits: [KitInfo]
    private(set) var isImporting = false
    var settings: AppSettings {
        didSet { if settings != oldValue { settings.save(to: defaults) } }
    }

    @ObservationIgnored let files: SongFiles
    @ObservationIgnored private let kitDirectory: URL
    @ObservationIgnored private let defaults: UserDefaults
    /// Counts what has been done to `songs`, so that a list read before that is not taken for the latest.
    @ObservationIgnored private var changes = 0

    init(songDirectory: URL, kitDirectory: URL, defaults: UserDefaults, presets: [Preset]) {
        files = SongFiles(directory: songDirectory)
        self.kitDirectory = kitDirectory
        self.defaults = defaults
        self.presets = presets
        settings = .load(from: defaults)
        kits = Self.kits(in: kitDirectory)
        refreshSongs()
    }

    // MARK: Songs

    /// The song that the next start of the app opens.
    var lastSongID: UUID? {
        get { defaults.string(forKey: Self.lastSongKey).flatMap(UUID.init) }
        set { defaults.set(newValue?.uuidString, forKey: Self.lastSongKey) }
    }

    /// Looks at the files again. Only needed for what did not go through here.
    func refreshSongs() {
        let changes = changes
        files.list { [weak self] result in
            guard let self else { return }
            guard changes == self.changes else { return refreshSongs() }
            switch result {
            case .success(let songs): (self.songs, folderProblem) = (songs, nil)
            case .failure(let error): folderProblem = "The folder for your songs can't be opened. \(error.reason)"
            }
        }
    }

    /// The song has been saved.
    func add(_ song: SongSummary) {
        changes += 1
        folderProblem = nil
        songs.removeAll { $0.id == song.id }
        songs.insert(song, at: songs.firstIndex { $0.updatedAt <= song.updatedAt } ?? songs.count)
    }

    func delete(_ id: UUID) throws {
        do {
            try files.now { try $0.delete(id: id) }
        } catch SongStoreError.notFound {
            // Somebody else has done it already.
        }
        changes += 1
        songs.removeAll { $0.id == id }
    }

    // MARK: Kits

    private static func kits(in directory: URL) -> [KitInfo] {
        [KitInfo(id: SynthKit.id, name: "Synth")] + KitLoader.list(in: directory)
    }

    /// The Synth kit fills the gaps of any other, and stands in for one that is gone.
    func kitSource(id: String) -> KitMaker.Source {
        { [kitDirectory] sampleRate in
            let synth = SynthKit.make(sampleRate: sampleRate)
            guard id != SynthKit.id, let kit = KitLoader.load(id: id, from: kitDirectory, sampleRate: sampleRate) else {
                return ResolvedKit(synth, fallback: nil, sampleRate: sampleRate)
            }
            return ResolvedKit(kit, fallback: synth, sampleRate: sampleRate)
        }
    }

    /// Copies the sounds of a folder into a new kit that has the folder's name. The folder itself is only read.
    func importKit(from folder: URL) async throws -> ImportReport {
        isImporting = true
        defer { isImporting = false }
        let report = try await Task.detached(priority: .userInitiated) { [kitDirectory] in
            let isScoped = folder.startAccessingSecurityScopedResource()
            defer { if isScoped { folder.stopAccessingSecurityScopedResource() } }
            return try KitImporter.importKit(from: folder, name: folder.lastPathComponent, into: kitDirectory,
                                             sampleRate: 48_000)
        }.value
        kits = Self.kits(in: kitDirectory)
        return report
    }
}
