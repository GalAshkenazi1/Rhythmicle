import DrumCore
import Foundation

/// The way to the song files. Whatever is asked for is done in that order, one thing at a time, so the last save of a song
/// is always the one that stays, and a deleted song stays deleted.
final class SongFiles: Sendable {
    private let directory: URL
    /// Nothing on it may wait for the main thread: `now` blocks that.
    let queue = DispatchQueue(label: "Song files", qos: .userInitiated)

    init(directory: URL) {
        self.directory = directory
    }

    /// Waits for it, and for everything asked for before. Only for what has to be certain before the app goes on, such as
    /// a save before another song is opened. That takes a few milliseconds.
    func now<T>(_ work: (SongStore) throws -> T) throws -> T {
        try queue.sync { try work(SongStore(directory: directory)) }
    }

    /// In the background. It has its place in the order as soon as this returns.
    @MainActor func later<T: Sendable>(_ work: @escaping @Sendable (SongStore) throws -> T,
                                       then: @escaping @MainActor @Sendable (Result<T, any Error>) -> Void) {
        queue.async { [directory] in
            // Made each time, which also brings back a folder that has gone.
            let result = Result { try work(SongStore(directory: directory)) }
            DispatchQueue.main.async { MainActor.assumeIsolated { then(result) } }
        }
    }

    /// Out of order, because reading every song may take a while and nobody should have to wait for it.
    @MainActor func list(then: @escaping @MainActor @Sendable (Result<[SongSummary], any Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [directory] in
            let result = Result { try SongStore(directory: directory).list() }
            DispatchQueue.main.async { MainActor.assumeIsolated { then(result) } }
        }
    }
}
