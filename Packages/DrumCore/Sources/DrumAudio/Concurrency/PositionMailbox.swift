import DrumCore
import Foundation
import Synchronization

/// Holds the latest playback position. The audio thread writes it; the screen and others read it.
///
/// Only one thread may write; any number may read. Neither side locks or allocates, and writing never waits.
///
/// There are two copies. Write number n fills copy n % 2 and then sets `completed` to n, so the copy that `completed`
/// points to is whole even if the writer is suspended in the middle of the next write. Each copy also carries the
/// number of the write that last began to fill it. A reader copies the fields and keeps them only if that number is
/// still n; otherwise the writer has lapped it, and it starts again from the newer `completed`.
///
/// The fields are relaxed atomics, which ARM may reorder. This is what keeps them in their place:
/// - `completed` is stored releasing and loaded acquiring. A reader that sees n sees all of write n, or later fields.
/// - The writer's releasing fence comes after the copy's number and before its fields; the reader's acquiring fence
///   comes after the fields and before the number. A reader that got any field of a later write therefore sees that
///   write's number too, or a later one, and drops the fields.
/// - The number is stored releasing and loaded acquiring. A reader that sees a later write's number thus sees, on its
///   next try, the `completed` of the write before that one. So each try that fails means a newer completed position,
///   and a suspended writer costs a reader at most one.
public final class PositionMailbox: @unchecked Sendable {
    /// The number of the last completed write. 0 stands for `PlaybackPosition.stopped`, put in place by `init`.
    private let completed = Atomic<UInt64>(0)
    private let evenWrites = Copy()
    private let oddWrites = Copy()

    public init() {
        evenWrites.store(PositionFields(.stopped))
    }

    /// Audio thread only.
    public func write(_ p: PlaybackPosition) {
        let fields = PositionFields(p)
        beginWrite(fields)
        completed.store(completed.load(ordering: .relaxed) &+ 1, ordering: .releasing)
    }

    /// The latest completed position, never older than the last one completed before the call. Tries again only when the
    /// writer completes another write in the meantime; at one write per audio block that is at most once in practice.
    public func read() -> PlaybackPosition {
        while true {
            let number = completed.load(ordering: .acquiring)
            let fields = number.isMultiple(of: 2)
                ? evenWrites.load(ifWrittenBy: number)
                : oddWrites.load(ifWrittenBy: number)
            if let fields { return fields.position }
        }
    }

    /// Everything but completing the write. Internal so that tests can leave one unfinished.
    func beginWrite(_ fields: PositionFields) {
        let number = completed.load(ordering: .relaxed) &+ 1
        if number.isMultiple(of: 2) {
            evenWrites.store(fields, number: number)
        } else {
            oddWrites.store(fields, number: number)
        }
    }

    private struct Copy: ~Copyable {
        /// The write that last began to fill this copy.
        private let number = Atomic<UInt64>(0)
        private let flags = Atomic<UInt64>(0)
        private let absoluteBeat = Atomic<UInt64>(0)
        private let barStartBeat = Atomic<UInt64>(0)
        private let barLengthBeats = Atomic<UInt64>(0)
        private let bpm = Atomic<UInt64>(0)
        private let hostTimeSeconds = Atomic<UInt64>(0)
        private let repeatIndex = Atomic<Int>(0)
        private let repeatCount = Atomic<Int>(0)
        private let trainerIncrease = Atomic<UInt64>(0)
        private let boxID = AtomicPair()
        private let queuedBoxID = AtomicPair()
        private let chainEntryID = AtomicPair()
        private let previousStartBeat = Atomic<UInt64>(0)
        private let previousLengthBeats = Atomic<UInt64>(0)
        private let previousBPM = Atomic<UInt64>(0)
        private let previousTrainerIncrease = Atomic<UInt64>(0)
        private let previousBoxID = AtomicPair()

        func store(_ fields: PositionFields, number: UInt64 = 0) {
            self.number.store(number, ordering: .releasing)
            atomicMemoryFence(ordering: .releasing)
            flags.store(fields.flags.rawValue, ordering: .relaxed)
            absoluteBeat.store(fields.absoluteBeat, ordering: .relaxed)
            barStartBeat.store(fields.barStartBeat, ordering: .relaxed)
            barLengthBeats.store(fields.barLengthBeats, ordering: .relaxed)
            bpm.store(fields.bpm, ordering: .relaxed)
            hostTimeSeconds.store(fields.hostTimeSeconds, ordering: .relaxed)
            repeatIndex.store(fields.repeatIndex, ordering: .relaxed)
            repeatCount.store(fields.repeatCount, ordering: .relaxed)
            trainerIncrease.store(fields.trainerIncrease, ordering: .relaxed)
            boxID.store(fields.boxID)
            queuedBoxID.store(fields.queuedBoxID)
            chainEntryID.store(fields.chainEntryID)
            previousStartBeat.store(fields.previousStartBeat, ordering: .relaxed)
            previousLengthBeats.store(fields.previousLengthBeats, ordering: .relaxed)
            previousBPM.store(fields.previousBPM, ordering: .relaxed)
            previousTrainerIncrease.store(fields.previousTrainerIncrease, ordering: .relaxed)
            previousBoxID.store(fields.previousBoxID)
        }

        /// Nil if a later write has begun to fill this copy.
        func load(ifWrittenBy expected: UInt64) -> PositionFields? {
            let fields = PositionFields(
                flags: PositionFlags(rawValue: flags.load(ordering: .relaxed)),
                absoluteBeat: absoluteBeat.load(ordering: .relaxed),
                barStartBeat: barStartBeat.load(ordering: .relaxed),
                barLengthBeats: barLengthBeats.load(ordering: .relaxed),
                bpm: bpm.load(ordering: .relaxed),
                hostTimeSeconds: hostTimeSeconds.load(ordering: .relaxed),
                repeatIndex: repeatIndex.load(ordering: .relaxed),
                repeatCount: repeatCount.load(ordering: .relaxed),
                trainerIncrease: trainerIncrease.load(ordering: .relaxed),
                boxID: boxID.load(),
                queuedBoxID: queuedBoxID.load(),
                chainEntryID: chainEntryID.load(),
                previousStartBeat: previousStartBeat.load(ordering: .relaxed),
                previousLengthBeats: previousLengthBeats.load(ordering: .relaxed),
                previousBPM: previousBPM.load(ordering: .relaxed),
                previousTrainerIncrease: previousTrainerIncrease.load(ordering: .relaxed),
                previousBoxID: previousBoxID.load())
            atomicMemoryFence(ordering: .acquiring)
            return number.load(ordering: .acquiring) == expected ? fields : nil
        }
    }
}

/// A position as the words that the mailbox stores. Converting is done outside the copying, to keep that short.
struct PositionFields {
    var flags: PositionFlags
    var absoluteBeat, barStartBeat, barLengthBeats, bpm, hostTimeSeconds: UInt64
    var repeatIndex, repeatCount: Int
    var trainerIncrease: UInt64
    /// Zero if the flags say there is none.
    var boxID, queuedBoxID, chainEntryID: SIMD2<UInt64>
    /// All zero if the flags say that there is no previous bar.
    var previousStartBeat, previousLengthBeats, previousBPM, previousTrainerIncrease: UInt64
    var previousBoxID: SIMD2<UInt64>
}

extension PositionFields {
    init(_ p: PlaybackPosition) {
        var flags: PositionFlags = []
        if p.isPlaying { flags.insert(.isPlaying) }
        if p.isCountIn { flags.insert(.isCountIn) }
        if p.mode == .chain { flags.insert(.isChain) }
        if p.boxID != nil { flags.insert(.hasBox) }
        if p.queuedBoxID != nil { flags.insert(.hasQueuedBox) }
        if p.chainEntryID != nil { flags.insert(.hasChainEntry) }
        if p.previousBar != nil { flags.insert(.hasPreviousBar) }
        if p.previousBar?.isCountIn == true { flags.insert(.previousIsCountIn) }
        self.init(flags: flags, absoluteBeat: p.absoluteBeat.bitPattern, barStartBeat: p.barStartBeat.bitPattern,
                  barLengthBeats: p.barLengthBeats.bitPattern, bpm: p.bpm.bitPattern,
                  hostTimeSeconds: p.hostTimeSeconds.bitPattern, repeatIndex: p.repeatIndex, repeatCount: p.repeatCount,
                  trainerIncrease: p.trainerIncrease.bitPattern,
                  boxID: Self.words(p.boxID), queuedBoxID: Self.words(p.queuedBoxID),
                  chainEntryID: Self.words(p.chainEntryID),
                  previousStartBeat: p.previousBar?.startBeat.bitPattern ?? 0,
                  previousLengthBeats: p.previousBar?.lengthBeats.bitPattern ?? 0,
                  previousBPM: p.previousBar?.bpm.bitPattern ?? 0,
                  previousTrainerIncrease: p.previousBar?.trainerIncrease.bitPattern ?? 0,
                  previousBoxID: Self.words(p.previousBar?.boxID))
    }

    var position: PlaybackPosition {
        PlaybackPosition(
            isPlaying: flags.contains(.isPlaying), absoluteBeat: Double(bitPattern: absoluteBeat),
            barStartBeat: Double(bitPattern: barStartBeat), barLengthBeats: Double(bitPattern: barLengthBeats),
            bpm: Double(bitPattern: bpm), boxID: flags.contains(.hasBox) ? Self.id(boxID) : nil,
            queuedBoxID: flags.contains(.hasQueuedBox) ? Self.id(queuedBoxID) : nil,
            isCountIn: flags.contains(.isCountIn), hostTimeSeconds: Double(bitPattern: hostTimeSeconds),
            mode: flags.contains(.isChain) ? .chain : .jam,
            chainEntryID: flags.contains(.hasChainEntry) ? Self.id(chainEntryID) : nil,
            repeatIndex: repeatIndex, repeatCount: repeatCount,
            trainerIncrease: Double(bitPattern: trainerIncrease),
            previousBar: flags.contains(.hasPreviousBar)
                ? PlayedBar(boxID: Self.id(previousBoxID), startBeat: Double(bitPattern: previousStartBeat),
                            lengthBeats: Double(bitPattern: previousLengthBeats), bpm: Double(bitPattern: previousBPM),
                            isCountIn: flags.contains(.previousIsCountIn),
                            trainerIncrease: Double(bitPattern: previousTrainerIncrease))
                : nil)
    }

    private static func words(_ id: UUID?) -> SIMD2<UInt64> {
        guard let id else { return .zero }
        return unsafeBitCast(id.uuid, to: SIMD2<UInt64>.self)
    }

    private static func id(_ words: SIMD2<UInt64>) -> UUID {
        UUID(uuid: unsafeBitCast(words, to: uuid_t.self))
    }
}

/// The fields that need only a bit, and which of the ids are present.
struct PositionFlags: OptionSet {
    let rawValue: UInt64

    static let isPlaying = PositionFlags(rawValue: 1 << 0)
    static let isCountIn = PositionFlags(rawValue: 1 << 1)
    static let isChain = PositionFlags(rawValue: 1 << 2)
    static let hasBox = PositionFlags(rawValue: 1 << 3)
    static let hasQueuedBox = PositionFlags(rawValue: 1 << 4)
    static let hasChainEntry = PositionFlags(rawValue: 1 << 5)
    static let hasPreviousBar = PositionFlags(rawValue: 1 << 6)
    static let previousIsCountIn = PositionFlags(rawValue: 1 << 7)
}

/// Two relaxed atomic words. Only the mailbox's write numbers make them belong together.
private struct AtomicPair: ~Copyable {
    private let first = Atomic<UInt64>(0)
    private let second = Atomic<UInt64>(0)

    func store(_ words: SIMD2<UInt64>) {
        first.store(words[0], ordering: .relaxed)
        second.store(words[1], ordering: .relaxed)
    }

    func load() -> SIMD2<UInt64> {
        SIMD2(first.load(ordering: .relaxed), second.load(ordering: .relaxed))
    }
}
