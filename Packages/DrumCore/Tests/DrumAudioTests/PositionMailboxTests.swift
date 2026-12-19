import DrumCore
import Foundation
import Synchronization
import Testing
@testable import DrumAudio

private extension UUID {
    init(filledWith n: UInt64) {
        self = withUnsafeBytes(of: (n, n)) { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}

private extension PlaybackPosition {
    /// Every field follows from `n`, so a mix of two positions never equals one of them.
    init(allFieldsFrom n: Int) {
        let number = Double(n)
        let id = UUID(filledWith: UInt64(n))
        self.init(isPlaying: n % 2 == 0, absoluteBeat: number, barStartBeat: number, barLengthBeats: number,
                  bpm: number, boxID: n % 3 == 0 ? nil : id, queuedBoxID: n % 5 == 0 ? nil : id,
                  isCountIn: n % 7 == 0, hostTimeSeconds: number, mode: n % 2 == 0 ? .jam : .chain,
                  chainEntryID: n % 11 == 0 ? nil : id, repeatIndex: n, repeatCount: n, trainerIncrease: number,
                  previousBar: n % 13 == 0 ? nil : PlayedBar(boxID: id, startBeat: number, lengthBeats: number,
                                                            bpm: number, isCountIn: n % 17 == 0,
                                                            trainerIncrease: number))
    }
}

@Test func stoppedIsAnEmptyJam() {
    #expect(PlaybackPosition.stopped == PlaybackPosition(
        isPlaying: false, absoluteBeat: 0, barStartBeat: 0, barLengthBeats: 0, bpm: 0, boxID: nil, queuedBoxID: nil,
        isCountIn: false, hostTimeSeconds: 0, mode: .jam, chainEntryID: nil, repeatIndex: 0, repeatCount: 1))
}

@Test func mailboxStartsStoppedAndReturnsTheLatestPosition() {
    let mailbox = PositionMailbox()
    #expect(mailbox.read() == .stopped)
    let position = PlaybackPosition(
        isPlaying: true, absoluteBeat: -1.5, barStartBeat: -4, barLengthBeats: 3.5, bpm: 97.3, boxID: UUID(),
        queuedBoxID: UUID(), isCountIn: true, hostTimeSeconds: 12_345.678, mode: .chain, chainEntryID: UUID(),
        repeatIndex: 2, repeatCount: 4, trainerIncrease: 12.5,
        previousBar: PlayedBar(boxID: UUID(), startBeat: -8, lengthBeats: 4, bpm: 200.1, isCountIn: true,
                               trainerIncrease: 7.25))
    mailbox.write(position)
    #expect(mailbox.read() == position)
    #expect(mailbox.read() == position)
    mailbox.write(.stopped)
    #expect(mailbox.read() == .stopped)
}

/// Flags and ids share words, so each is checked without the others.
@Test func mailboxKeepsFlagsAndIDsApart() {
    let mailbox = PositionMailbox()
    let changes: [(inout PlaybackPosition) -> Void] = [
        { $0.isPlaying = true }, { $0.isCountIn = true }, { $0.mode = .chain }, { $0.boxID = UUID() },
        { $0.queuedBoxID = UUID() }, { $0.chainEntryID = UUID() }, { $0.boxID = UUID(filledWith: 0) },
        { $0.previousBar = PlayedBar(boxID: UUID(filledWith: 0), startBeat: 0, lengthBeats: 0, bpm: 0, isCountIn: false) },
        { $0.previousBar = PlayedBar(boxID: UUID(), startBeat: 0, lengthBeats: 0, bpm: 0, isCountIn: true) },
    ]
    for change in changes {
        var position = PlaybackPosition.stopped
        change(&position)
        mailbox.write(position)
        #expect(mailbox.read() == position)
    }
}

@Test func mailboxNeverTears() {
    let writes = 200_000
    let mailbox = PositionMailbox()
    mailbox.write(PlaybackPosition(allFieldsFrom: 0))
    let done = Flag()
    let writer = BackgroundThread {
        for n in 1...writes { mailbox.write(PlaybackPosition(allFieldsFrom: n)) }
        done.raise()
    }
    var torn = 0
    var backwards = 0
    var distinct = 0
    var latest = 0
    while !done.isRaised {
        let position = mailbox.read()
        if !(position.absoluteBeat == position.barStartBeat && position.barStartBeat == position.bpm)
            || position != PlaybackPosition(allFieldsFrom: position.repeatIndex) { torn += 1 }
        if position.repeatIndex < latest { backwards += 1 }
        if position.repeatIndex > latest { distinct += 1 }
        latest = position.repeatIndex
    }
    writer.join()
    #expect(torn == 0)
    #expect(backwards == 0)
    #expect(distinct > 1, "the reader never overlapped the writer")
    #expect(mailbox.read() == PlaybackPosition(allFieldsFrom: writes))
}

/// A write that has filled in every field but is not completed.
private let unfinished = PositionFields(PlaybackPosition(allFieldsFrom: 1_000))

/// Wherever the writer is stopped in the middle of a write, the one before it stays readable.
@Test(arguments: [1, 2, 3, 50]) func firstReadDuringAnUnfinishedWriteIsTheLastCompletedOne(writes: Int) {
    let mailbox = PositionMailbox()
    for n in 1...writes { mailbox.write(PlaybackPosition(allFieldsFrom: n)) }
    mailbox.beginWrite(unfinished)
    #expect(mailbox.read() == PlaybackPosition(allFieldsFrom: writes))
}

@Test func unreadWritesAreNotForgottenDuringAnUnfinishedWrite() {
    let mailbox = PositionMailbox()
    mailbox.beginWrite(unfinished)
    #expect(mailbox.read() == .stopped)
    let other = PositionMailbox()
    other.write(PlaybackPosition(allFieldsFrom: 1))
    #expect(other.read() == PlaybackPosition(allFieldsFrom: 1))
    for n in 2...101 { other.write(PlaybackPosition(allFieldsFrom: n)) }
    other.beginWrite(unfinished)
    #expect(other.read() == PlaybackPosition(allFieldsFrom: 101))
}

@Test func readIsNeverOlderThanTheLastWriteCompletedBeforeIt() {
    let writes = 1_000_000
    let mailbox = PositionMailbox()
    let completed = Counter()
    let position = PlaybackPosition(allFieldsFrom: 1)
    let writer = BackgroundThread {
        var position = position
        for n in 1...writes {
            position.repeatIndex = n
            mailbox.write(position)
            completed.set(n)
        }
    }
    var stale = 0
    var worst = 0
    var reads = 0
    while completed.value < writes {
        let before = completed.value
        let age = before - mailbox.read().repeatIndex
        if age > 0 { stale += 1 }
        worst = max(worst, age)
        reads += 1
    }
    writer.join()
    #expect(stale == 0, "\(stale) of \(reads) reads, by up to \(worst) writes")
    #expect(reads > 100)
}

private final class Counter: Sendable {
    private let count = Atomic<Int>(0)
    var value: Int { count.load(ordering: .acquiring) }
    func set(_ value: Int) { count.store(value, ordering: .releasing) }
}

private final class Flag: Sendable {
    private let raised = Atomic<Bool>(false)
    var isRaised: Bool { raised.load(ordering: .acquiring) }
    func raise() { raised.store(true, ordering: .releasing) }
}
