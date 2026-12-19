import Synchronization

/// A fixed-size first-in, first-out queue between two threads, for getting values on and off the audio thread.
///
/// One thread may call `push` and one thread may call `pop`; a second producer or a second consumer is a data race. The
/// two may run at the same time. Neither ever waits, locks or allocates.
///
/// An element is handed over for good: once it is pushed neither the queue nor the producer keeps a reference, provided
/// that the producer passes its last one with `consume`. Whatever the element holds is then freed by the consumer.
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

    /// Frees whatever is still queued, on the thread that drops the last reference to the queue. That must never be the
    /// audio thread.
    deinit {
        slots.deinitialize(count: capacity)
        slots.deallocate()
    }

    /// How many elements are queued. Either of the two threads may ask. Meanwhile the other one can only change it in the
    /// asker's favour: the consumer finds at least this many, the producer at most. All of them can be popped, and so can
    /// whatever was pushed to other queues before them.
    var count: Int {
        tail.load(ordering: .acquiring) &- head.load(ordering: .acquiring)
    }

    /// Producer thread only. Whether that many more can be pushed.
    func hasRoom(for elements: Int) -> Bool {
        capacity - count >= elements
    }

    /// Producer thread only. Returns false if the queue is full. The element is then dropped here, so a producer that
    /// passed its last reference frees it: the audio thread has to make sure of room first.
    public func push(_ element: consuming Element) -> Bool {
        let tail = tail.load(ordering: .relaxed)
        // Acquiring: the consumer is done with the slot before this thread writes to it.
        guard tail &- head.load(ordering: .acquiring) < capacity else { return false }
        slots[tail & (capacity - 1)] = consume element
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
