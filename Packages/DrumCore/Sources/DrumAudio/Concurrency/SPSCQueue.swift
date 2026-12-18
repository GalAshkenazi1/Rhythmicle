import Synchronization

/// A fixed-size first-in, first-out queue between two threads, for getting values on and off the audio thread.
///
/// One thread may call `push` and one thread may call `pop`; a second producer or a second consumer is a data race. The
/// two may run at the same time. Neither ever waits, locks or allocates.
///
/// A popped element belongs to the consumer alone: the queue keeps no reference, so an object is never freed on the
/// producer's thread because its slot is used again.
public final class SPSCQueue<Element: Sendable>: @unchecked Sendable {
    private let capacity: Int
    private let slots: UnsafeMutablePointer<Element?>

    // Both only ever count up; the low bits are the slot. They are equal when the queue is empty and `capacity` apart
    // when it is full. The padding keeps them on separate cache lines (128 bytes on Apple silicon), so that the two
    // threads do not slow each other down.
    /// The next element to pop. Written by the consumer only.
    private let head = Atomic<Int>(0)
    private let padding = SIMD16<Int64>()
    /// The next slot to fill. Written by the producer only.
    private let tail = Atomic<Int>(0)

    /// - Parameter capacity: Rounded up to a power of two, at least 1. All memory is allocated here.
    public init(capacity: Int) {
        var rounded = 1
        while rounded < capacity { rounded *= 2 }
        self.capacity = rounded
        slots = .allocate(capacity: rounded)
        slots.initialize(repeating: nil, count: rounded)
    }

    /// Releases whatever is still queued.
    deinit {
        slots.deinitialize(count: capacity)
        slots.deallocate()
    }

    /// Producer thread only. Returns false, and does not take the element, if the queue is full.
    public func push(_ element: Element) -> Bool {
        let tail = tail.load(ordering: .relaxed)
        // Acquiring: the consumer is done with the slot before this thread writes to it.
        guard tail &- head.load(ordering: .acquiring) < capacity else { return false }
        slots[tail & (capacity - 1)] = element
        // Releasing: the element is in its slot before the consumer sees it counted.
        self.tail.store(tail &+ 1, ordering: .releasing)
        return true
    }

    /// Consumer thread only. Returns nil if the queue is empty.
    public func pop() -> Element? {
        let head = head.load(ordering: .relaxed)
        guard head != tail.load(ordering: .acquiring) else { return nil }
        let element = slots[head & (capacity - 1)].take()
        self.head.store(head &+ 1, ordering: .releasing)
        return element
    }
}
