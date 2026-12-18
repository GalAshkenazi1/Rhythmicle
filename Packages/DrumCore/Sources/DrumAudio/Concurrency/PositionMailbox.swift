import DrumCore
import Foundation
import Synchronization

/// Where playback is at the start of an audio block.
public struct PlaybackPosition: Sendable, Equatable {
    public var isPlaying: Bool
    public var absoluteBeat: Double
    public var barStartBeat: Double
    public var barLengthBeats: Double
    public var bpm: Double
    public var boxID: UUID?
    public var queuedBoxID: UUID?
    public var isCountIn: Bool
    /// Host time of the start of the block.
    public var hostTimeSeconds: Double
    /// The transport's mode, which changes to jam by itself when a box is queued in chain mode.
    public var mode: PlayMode
    /// The chain entry the bar belongs to, and which of its repeats the bar is, counted from 0. As in `BarPlan`.
    public var chainEntryID: UUID?
    public var repeatIndex: Int
    public var repeatCount: Int

    public init(isPlaying: Bool, absoluteBeat: Double, barStartBeat: Double, barLengthBeats: Double, bpm: Double,
                boxID: UUID?, queuedBoxID: UUID?, isCountIn: Bool, hostTimeSeconds: Double, mode: PlayMode,
                chainEntryID: UUID? = nil, repeatIndex: Int = 0, repeatCount: Int = 1) {
        self.isPlaying = isPlaying
        self.absoluteBeat = absoluteBeat
        self.barStartBeat = barStartBeat
        self.barLengthBeats = barLengthBeats
        self.bpm = bpm
        self.boxID = boxID
        self.queuedBoxID = queuedBoxID
        self.isCountIn = isCountIn
        self.hostTimeSeconds = hostTimeSeconds
        self.mode = mode
        self.chainEntryID = chainEntryID
        self.repeatIndex = repeatIndex
        self.repeatCount = repeatCount
    }

    public static let stopped = PlaybackPosition(
        isPlaying: false, absoluteBeat: 0, barStartBeat: 0, barLengthBeats: 0, bpm: 0, boxID: nil, queuedBoxID: nil,
        isCountIn: false, hostTimeSeconds: 0, mode: .jam)
}

/// Holds the latest playback position. The audio thread writes it; the screen and others read it.
///
/// Only one thread may write, and writing never waits, locks or allocates. Any number of threads may read. Reading
/// takes a lock that only readers share, so do not read on the audio thread.
///
/// This is a seqlock: `sequence` is odd during a write, and a read counts only if it saw the same even number before
/// and after. The fields are relaxed atomics, which can be reordered, so two fences keep them inside those bounds:
/// - The writer's releasing fence comes after the odd number and before the fields; the reader's acquiring fence comes
///   after the fields and before the second look at `sequence`. A reader that saw any field of a write therefore also
///   sees that write's odd number, or a later one, and drops the copy.
/// - The even number is stored releasing and first loaded acquiring, so a reader that sees it sees all its fields.
public final class PositionMailbox: @unchecked Sendable {
    private let sequence = Atomic<UInt64>(0)

    // Initially the same as `PlaybackPosition.stopped`.
    private let flags = Atomic<UInt64>(0)
    private let absoluteBeat = Atomic<UInt64>(0)
    private let barStartBeat = Atomic<UInt64>(0)
    private let barLengthBeats = Atomic<UInt64>(0)
    private let bpm = Atomic<UInt64>(0)
    private let hostTimeSeconds = Atomic<UInt64>(0)
    private let repeatIndex = Atomic<Int>(0)
    private let repeatCount = Atomic<Int>(1)
    private let boxID = AtomicID()
    private let queuedBoxID = AtomicID()
    private let chainEntryID = AtomicID()

    /// The newest position any reader has copied whole, and its sequence number. The writer never touches it.
    private let lastRead = Mutex((sequence: UInt64(0), position: PlaybackPosition.stopped))

    /// A write takes well under a microsecond, so this many tries outlast any write that is making progress.
    private static let readAttempts = 100

    public init() {}

    /// Audio thread only.
    public func write(_ p: PlaybackPosition) {
        var flags: Flags = []
        if p.isPlaying { flags.insert(.isPlaying) }
        if p.isCountIn { flags.insert(.isCountIn) }
        if p.mode == .chain { flags.insert(.isChain) }
        if p.boxID != nil { flags.insert(.hasBox) }
        if p.queuedBoxID != nil { flags.insert(.hasQueuedBox) }
        if p.chainEntryID != nil { flags.insert(.hasChainEntry) }

        beginWrite()
        self.flags.store(flags.rawValue, ordering: .relaxed)
        absoluteBeat.store(p.absoluteBeat.bitPattern, ordering: .relaxed)
        barStartBeat.store(p.barStartBeat.bitPattern, ordering: .relaxed)
        barLengthBeats.store(p.barLengthBeats.bitPattern, ordering: .relaxed)
        bpm.store(p.bpm.bitPattern, ordering: .relaxed)
        hostTimeSeconds.store(p.hostTimeSeconds.bitPattern, ordering: .relaxed)
        repeatIndex.store(p.repeatIndex, ordering: .relaxed)
        repeatCount.store(p.repeatCount, ordering: .relaxed)
        if let id = p.boxID { boxID.store(id) }
        if let id = p.queuedBoxID { queuedBoxID.store(id) }
        if let id = p.chainEntryID { chainEntryID.store(id) }
        endWrite()
    }

    /// The latest position. If the writer was suspended in the middle of a write, this gives up after a bounded number
    /// of tries and returns the newest position that was read before (`stopped` if there was none).
    public func read() -> PlaybackPosition {
        for _ in 0..<Self.readAttempts {
            let before = sequence.load(ordering: .acquiring)
            guard before.isMultiple(of: 2) else { continue }
            let position = copyFields()
            atomicMemoryFence(ordering: .acquiring)
            guard sequence.load(ordering: .relaxed) == before else { continue }
            lastRead.withLock { if before > $0.sequence { $0 = (before, position) } }
            return position
        }
        return lastRead.withLock { $0.position }
    }

    /// Internal so that tests can leave a write unfinished.
    func beginWrite() {
        sequence.store(sequence.load(ordering: .relaxed) &+ 1, ordering: .relaxed)
        atomicMemoryFence(ordering: .releasing)
    }

    func endWrite() {
        sequence.store(sequence.load(ordering: .relaxed) &+ 1, ordering: .releasing)
    }

    /// May mix fields of different writes; only `read()` can tell.
    private func copyFields() -> PlaybackPosition {
        let flags = Flags(rawValue: flags.load(ordering: .relaxed))
        return PlaybackPosition(
            isPlaying: flags.contains(.isPlaying),
            absoluteBeat: Double(bitPattern: absoluteBeat.load(ordering: .relaxed)),
            barStartBeat: Double(bitPattern: barStartBeat.load(ordering: .relaxed)),
            barLengthBeats: Double(bitPattern: barLengthBeats.load(ordering: .relaxed)),
            bpm: Double(bitPattern: bpm.load(ordering: .relaxed)),
            boxID: flags.contains(.hasBox) ? boxID.load() : nil,
            queuedBoxID: flags.contains(.hasQueuedBox) ? queuedBoxID.load() : nil,
            isCountIn: flags.contains(.isCountIn),
            hostTimeSeconds: Double(bitPattern: hostTimeSeconds.load(ordering: .relaxed)),
            mode: flags.contains(.isChain) ? .chain : .jam,
            chainEntryID: flags.contains(.hasChainEntry) ? chainEntryID.load() : nil,
            repeatIndex: repeatIndex.load(ordering: .relaxed),
            repeatCount: repeatCount.load(ordering: .relaxed))
    }
}

/// The fields that need only a bit, and which of the ids are present.
private struct Flags: OptionSet {
    let rawValue: UInt64

    static let isPlaying = Flags(rawValue: 1 << 0)
    static let isCountIn = Flags(rawValue: 1 << 1)
    static let isChain = Flags(rawValue: 1 << 2)
    static let hasBox = Flags(rawValue: 1 << 3)
    static let hasQueuedBox = Flags(rawValue: 1 << 4)
    static let hasChainEntry = Flags(rawValue: 1 << 5)
}

/// A `UUID` as two relaxed atomic words. Only the mailbox's sequence number makes them belong together.
private struct AtomicID: ~Copyable {
    private let first = Atomic<UInt64>(0)
    private let second = Atomic<UInt64>(0)

    func store(_ id: UUID) {
        let words = unsafeBitCast(id.uuid, to: SIMD2<UInt64>.self)
        first.store(words[0], ordering: .relaxed)
        second.store(words[1], ordering: .relaxed)
    }

    func load() -> UUID {
        let words = SIMD2(first.load(ordering: .relaxed), second.load(ordering: .relaxed))
        return UUID(uuid: unsafeBitCast(words, to: uuid_t.self))
    }
}
