import Foundation

/// Runs `body` on a thread of its own. Call `join()` to wait for it.
final class BackgroundThread: Sendable {
    private let finished = DispatchSemaphore(value: 0)

    init(_ body: @escaping @Sendable () -> Void) {
        let finished = finished
        Thread {
            body()
            finished.signal()
        }.start()
    }

    func join() { finished.wait() }
}
