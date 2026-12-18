import Darwin

/// Counts the memory calls (malloc, calloc, realloc, free) one thread makes, through the hook that libmalloc offers to
/// its own logging tools.
enum AllocationCounter {
    struct Count: Equatable {
        var allocations = 0
        var frees = 0
    }

    private typealias Hook = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void

    /// Only one count can run at a time.
    nonisolated(unsafe) private static let lock: UnsafeMutablePointer<pthread_mutex_t> = {
        let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(lock, nil)
        return lock
    }()

    /// The same on a thread that has not run anything yet.
    static func countOnNewThread(_ body: @escaping @Sendable () -> Void) -> Count? {
        let result = UnsafeMutablePointer<Count?>.allocate(capacity: 1)
        defer { result.deallocate() }
        nonisolated(unsafe) let target = result
        BackgroundThread { target.initialize(to: count(body)) }.join()
        return result.pointee
    }

    /// Counts what `body` does on the calling thread; nil if the system has no such hook.
    static func count(_ body: () -> Void) -> Count? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return nil }
        let logger = symbol.assumingMemoryBound(to: Hook?.self)
        pthread_mutex_lock(lock)
        defer { pthread_mutex_unlock(lock) }

        // Writing to it also sets it up, which has to happen before the hook is in place.
        state.pointee = State(thread: pthread_self())
        let previous = logger.pointee
        logger.pointee = { type, _, _, _, _, _ in
            // Called inside malloc on every thread, so nothing here may allocate. That rules out variables that Swift
            // guards with exclusivity checks: those use thread-local storage, which is allocated on first use.
            guard pthread_self() == state.pointee.thread else { return }
            // Bits of libmalloc's `stack_logging_type`. A realloc has both.
            if type & 2 != 0 { state.pointee.count.allocations += 1 }
            if type & 4 != 0 { state.pointee.count.frees += 1 }
        }
        body()
        logger.pointee = previous
        return state.pointee.count
    }
}

private struct State {
    var thread: pthread_t
    var count = AllocationCounter.Count()
}

/// Changed only by the counted thread while the hook is in place.
nonisolated(unsafe) private let state: UnsafeMutablePointer<State> = {
    let state = UnsafeMutablePointer<State>.allocate(capacity: 1)
    state.initialize(to: State(thread: pthread_self()))
    return state
}()
