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
                  chainEntryID: n % 11 == 0 ? nil : id, repeatIndex: n, repeatCount: n)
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
        repeatIndex: 2, repeatCount: 4)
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

/// A render thread stopped in the middle of a write must not hang the screen.
@Test func readGivesUpOnAnUnfinishedWrite() {
    let untouched = PositionMailbox()
    untouched.beginWrite()
    #expect(untouched.read() == .stopped)

    let mailbox = PositionMailbox()
    let first = PlaybackPosition(allFieldsFrom: 1)
    mailbox.write(first)
    #expect(mailbox.read() == first)
    mailbox.beginWrite()
    #expect(mailbox.read() == first)
    mailbox.endWrite()
    let second = PlaybackPosition(allFieldsFrom: 2)
    mailbox.write(second)
    #expect(mailbox.read() == second)
}

private final class Flag: Sendable {
    private let raised = Atomic<Bool>(false)
    var isRaised: Bool { raised.load(ordering: .acquiring) }
    func raise() { raised.store(true, ordering: .releasing) }
}
