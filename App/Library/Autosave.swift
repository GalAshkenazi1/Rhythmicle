import DrumCore
import Foundation
import Observation

/// Writes the open song to its file a moment after each edit, and knows what has not got there yet.
@MainActor @Observable final class Autosave {
    struct Timing {
        /// From the last edit to the save.
        var delay = Duration.seconds(1)
        /// From the first edit to the save, for someone who edits without a pause.
        var longestWait = Duration.seconds(5)
        /// After a save that failed.
        var retry = Duration.seconds(5)
    }

    /// Why the latest edits are not saved, for the user. It is tried again until it works.
    private(set) var problem: String?

    @ObservationIgnored private let files: SongFiles
    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private let didSave: (SongSummary) -> Void

    /// The song with its latest edits, until a save that has them all is known to have worked.
    @ObservationIgnored private var unsaved: Song?
    @ObservationIgnored private var edits = 0
    @ObservationIgnored private var firstUnsavedEdit: ContinuousClock.Instant?
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// Saves are numbered, because the news of one can arrive after that of a later one.
    @ObservationIgnored private var saves = 0
    @ObservationIgnored private var latestNews = 0

    init(files: SongFiles, timing: Timing, didSave: @escaping (SongSummary) -> Void) {
        self.files = files
        self.timing = timing
        self.didSave = didSave
    }

    var hasUnsavedChanges: Bool { unsaved != nil }

    /// Takes note of an edit, and saves it after the delay.
    func note(_ song: Song) {
        unsaved = song
        edits += 1
        let now = ContinuousClock.now, first = firstUnsavedEdit ?? now
        firstUnsavedEdit = first
        save(after: max(.zero, min(timing.delay, timing.longestWait - first.duration(to: now))))
    }

    /// Returns whether everything is in the file now. If not, `problem` says why.
    @discardableResult func saveNow() -> Bool {
        timer?.cancel()
        guard let (song, edit, number) = nextSave() else { return true }
        finish(number, edit: edit, song, Result { try files.now { try $0.save(song) } })
        return unsaved == nil
    }

    /// For a song that has been deleted: nothing more is written, and a save on its way no longer counts.
    func forget() {
        timer?.cancel()
        unsaved = nil
        firstUnsavedEdit = nil
        problem = nil
        latestNews = saves
    }

    private func save(after delay: Duration) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, let (song, edit, number) = nextSave() else { return }
            files.later { try $0.save(song) } then: { [weak self] in self?.finish(number, edit: edit, song, $0) }
        }
    }

    private func nextSave() -> (song: Song, edit: Int, number: Int)? {
        guard var song = unsaved else { return nil }
        // Only on the copy: on the open song it would be an edit, and be saved again for ever.
        song.updatedAt = .now
        firstUnsavedEdit = nil
        saves += 1
        return (song, edits, saves)
    }

    private func finish(_ number: Int, edit: Int, _ song: Song, _ result: Result<SongSummary, any Error>) {
        guard number > latestNews else { return }
        latestNews = number
        switch result {
        case .success(let summary):
            problem = nil
            if edit == edits { unsaved = nil }
            didSave(summary)
        case .failure(let error):
            problem = "“\(song.name)” isn't saved. \(error.reason) Rhythmicle keeps trying."
            // With newer edits the timer is running already.
            if edit == edits { save(after: timing.retry) }
        }
    }
}

extension Error {
    /// Why a song or its file could not be used, in a sentence for the user.
    var reason: String {
        switch self {
        case SongStoreError.notFound: return "The file is gone."
        case SongStoreError.unsupportedSchema: return "It was saved by another version of Rhythmicle."
        case SongStoreError.unreadable: return "The file is damaged, or it isn't a Rhythmicle song."
        default: break
        }
        let errors = [self as NSError] + (self as NSError).underlyingErrors.map { $0 as NSError }
        let isFull = errors.contains {
            ($0.domain == NSCocoaErrorDomain && $0.code == CocoaError.fileWriteOutOfSpace.rawValue)
                || ($0.domain == NSPOSIXErrorDomain && [ENOSPC, EDQUOT].contains(Int32($0.code)))
        }
        return isFull ? "There is not enough free space." : localizedDescription
    }
}
