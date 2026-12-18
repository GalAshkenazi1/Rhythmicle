import Foundation
import Synchronization
import Testing
@testable import DrumAudio

@Test func fifoOrder() {
    let queue = SPSCQueue<Int>(capacity: 8)
    #expect(queue.pop() == nil)
    // Enough rounds to go around the storage several times.
    for round in 0..<10 {
        for value in 0..<5 { #expect(queue.push(round * 5 + value)) }
        #expect((0..<5).map { _ in queue.pop() } == (0..<5).map { round * 5 + $0 })
        #expect(queue.pop() == nil)
    }
}

@Test func pushFailsWhenFull() {
    let queue = SPSCQueue<Int>(capacity: 4)
    #expect((0..<5).map { queue.push($0) } == [true, true, true, true, false])
    #expect(queue.pop() == 0)
    #expect(queue.push(5))
    #expect(!queue.push(6))
    #expect((0..<5).map { _ in queue.pop() } == [1, 2, 3, 5, nil])
}

@Test(arguments: [(-1, 1), (0, 1), (1, 1), (3, 4), (5, 8)])
func capacityIsRoundedUpToAPowerOfTwo(asked: Int, actual: Int) {
    let queue = SPSCQueue<Int>(capacity: asked)
    #expect((0...actual).map { queue.push($0) } == (0...actual).map { $0 < actual })
}

@Test func threadedTransferKeepsOrder() {
    let count = 1_000_000
    let queue = SPSCQueue<Int>(capacity: 1024)
    let producer = BackgroundThread {
        for value in 0..<count {
            while !queue.push(value) { sched_yield() }
        }
    }
    var received = 0
    var outOfOrder = 0
    while received < count {
        guard let value = queue.pop() else {
            sched_yield()
            continue
        }
        if value != received { outOfOrder += 1 }
        received += 1
    }
    producer.join()
    #expect(outOfOrder == 0)
    #expect(queue.pop() == nil)
}

private final class Token: Sendable {
    let value: Int
    private let onRelease: @Sendable () -> Void

    init(_ value: Int = 0, onRelease: @escaping @Sendable () -> Void) {
        self.value = value
        self.onRelease = onRelease
    }

    deinit { onRelease() }
}

private final class Counter: Sendable {
    private let count = Atomic<Int>(0)
    var value: Int { count.load(ordering: .acquiring) }
    func add() { count.add(1, ordering: .acquiringAndReleasing) }
}

@Test func poppedElementsAreNotKeptByTheQueue() {
    let released = Counter()
    let queue = SPSCQueue<Token>(capacity: 4)
    #expect(queue.push(Token { released.add() }))
    #expect(released.value == 0)
    _ = queue.pop()
    #expect(released.value == 1)
}

@Test func deinitReleasesWhatIsStillQueued() {
    let released = Counter()
    do {
        let queue = SPSCQueue<Token>(capacity: 4)
        for _ in 0..<3 { #expect(queue.push(Token { released.add() })) }
        _ = queue.pop()
        #expect(released.value == 1)
    }
    #expect(released.value == 3)
}

@Test func objectsHandedToAnotherThreadAreReleasedOnce() {
    let count = 50_000
    let released = Counter()
    let queue = SPSCQueue<Token>(capacity: 16)
    let producer = BackgroundThread {
        for value in 0..<count {
            let token = Token(value) { released.add() }
            while !queue.push(token) { sched_yield() }
        }
    }
    var received = 0
    var outOfOrder = 0
    while received < count {
        guard let token = queue.pop() else {
            sched_yield()
            continue
        }
        if token.value != received { outOfOrder += 1 }
        received += 1
    }
    producer.join()
    #expect(outOfOrder == 0)
    #expect(released.value == count)
}

private struct Twice<Value: Sendable>: Sendable {
    var first: Value
    var second: Value

    init(_ make: () -> Value) {
        first = make()
        second = make()
    }
}

/// The audio thread hands old songs and kits over like this, and must not be the one to free them.
@Test func theProducerNeverReleasesWhatItHandsOver() {
    // Like a song, each value holds many objects. A copy left in `push` or its caller takes a while to release, which
    // gives the consumer time to release its own first.
    typealias Value = Twice<Twice<Twice<Twice<Twice<Token>>>>>
    let count = 40_000
    let released = Counter()
    let releasedElsewhere = Counter()
    let consumer = pthread_self().hashValue
    // Room for all, because an element that is turned away stays with the producer.
    let queue = SPSCQueue<Value>(capacity: count)
    let producer = BackgroundThread {
        func token() -> Token {
            Token {
                released.add()
                if pthread_self().hashValue != consumer { releasedElsewhere.add() }
            }
        }
        for _ in 0..<count {
            let value = Value { Twice { Twice { Twice { Twice { token() } } } } }
            _ = queue.push(consume value)
        }
    }
    var received = 0
    while received < count {
        // Without a pause, to take each value while `push` may still be returning.
        if queue.pop() != nil { received += 1 }
    }
    producer.join()
    #expect(released.value == count * 32)
    #expect(releasedElsewhere.value == 0)
}
