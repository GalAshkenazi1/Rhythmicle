import Foundation

public enum PlayMode: String, Codable, Sendable {
    /// Loop one box; other boxes are queued by hand.
    case jam
    /// Play the song's chain in order, then start it again.
    case chain
}

/// Decides, bar by bar, which box plays next and how fast.
///
/// The audio renderer owns one and calls `nextBar()` at every bar line. After `init`, nothing here allocates, locks or
/// traps. `update(song:)` does release the previous song, so the caller has to keep that alive elsewhere if freeing it
/// on the audio thread matters.
///
/// `BarPlan.bpm` is the exact tempo a bar is played at. Do not work it out again from the song's tempo and
/// `trainerIncrease`: that leaves out the limits, and rounding can put the sum just beside the trainer's target.
public struct Transport: Sendable {
    public private(set) var mode: PlayMode
    /// The box of the latest bar. Until the first bar after the count-in, the box playback started with. After
    /// `update(song:)` that box may no longer be in the song; this keeps naming it until the next bar.
    public private(set) var currentBoxID: UUID
    /// The box that takes over at the next bar line. Always nil in chain mode.
    public private(set) var queuedBoxID: UUID?
    /// BPM added by the tempo trainer since playback started. For the tempo itself, use `BarPlan.bpm`.
    public private(set) var trainerIncrease: Double = 0

    private var song: Song
    private var countInLeft: Int
    private var nextBarIndex = 0
    private var nextStartBeat = 0.0
    /// The chain entry of the latest bar, or nil if that bar did not come from the chain.
    private var position: ChainPosition?
    private var restartsChain = false
    /// Loops completed since the trainer last had its turn.
    private var loops = 0

    /// - Parameter startBoxID: The box to start with; an unknown one means the first box. In chain mode playback starts
    ///   at that box's first chain entry. Without one, or if it has no entry, the chain plays from its start.
    public init(song: Song, mode: PlayMode = .jam, startBoxID: UUID? = nil, includeCountIn: Bool = true) {
        _ = Self.rehearsal
        self.init(unrehearsed: song, mode: mode, startBoxID: startBoxID, includeCountIn: includeCountIn)
    }

    private init(unrehearsed song: Song, mode: PlayMode, startBoxID: UUID?, includeCountIn: Bool) {
        self.song = song
        self.mode = mode
        countInLeft = includeCountIn ? song.countInBars.clamped(to: Limits.countInBars) : 0

        let firstBoxID = song.boxes.first?.id
        let startID = startBoxID.flatMap { song.box($0)?.id } ?? firstBoxID
        currentBoxID = startID ?? startBoxID ?? UUID()
        guard mode == .chain else { return }
        if startBoxID != nil, let startID {
            position = ChainPosition(startingAt: startID, in: song)
        }
        if let first = ChainPosition.next(after: position, in: song) { currentBoxID = first.boxID }
    }

    /// The Swift runtime allocates some types (optionals and tuples holding a `UUID`, say) the first time they are
    /// used. Going through every call once, before the first transport exists, keeps that off the audio thread.
    private static let rehearsal: Void = {
        let boxes = ["A", "B"].map { Box(name: $0, meter: Meter(4, 4), rings: []) }
        let song = Song(name: "", bpm: 100, boxes: boxes,
                        chain: [UUID(), boxes[0].id, boxes[1].id].map { ChainEntry(boxID: $0, repeats: 2) },
                        tempoTrainer: TempoTrainer(isOn: true, everyLoops: 1))
        var reordered = song
        reordered.chain.reverse()
        var shorter = song
        shorter.boxes.removeLast()
        var transport = Transport(unrehearsed: song, mode: .chain, startBoxID: boxes[1].id, includeCountIn: true)
        for edited in [song, reordered, shorter, song] {
            transport.update(song: edited)
            for _ in 0..<6 { _ = transport.nextBar() }
            transport.queue(boxID: boxes[0].id)
            transport.queue(boxID: boxes[0].id)
            transport.queue(boxID: boxes[0].id)
            _ = transport.nextBar()
            transport.setMode(.chain)
            _ = transport.nextBar()
        }
    }()

    /// Plays the box from the next bar line on, in jam mode. Queueing the queued box again cancels. An unknown box is
    /// ignored.
    public mutating func queue(boxID: UUID) {
        guard song.box(boxID) != nil else { return }
        queuedBoxID = queuedBoxID == boxID ? nil : boxID
        mode = .jam
    }

    /// Jam mode loops the current box. Chain mode drops the queue and starts the chain from the top at the next bar,
    /// even if the chain is already playing.
    public mutating func setMode(_ mode: PlayMode) {
        self.mode = mode
        restartsChain = mode == .chain
        if mode == .chain { queuedBoxID = nil }
    }

    /// Takes over an edited song from the next bar on. Deleted boxes are unqueued, and chain entries pointing at them
    /// are skipped.
    public mutating func update(song: Song) {
        self.song = song
        if let queued = queuedBoxID, song.box(queued) == nil { queuedBoxID = nil }
        position?.refresh(in: song)
    }

    /// The plan for the upcoming bar. Each call moves one bar on.
    public mutating func nextBar() -> BarPlan {
        if countInLeft > 0 {
            let plan = plan(boxID: upcoming().boxID, barIndex: -countInLeft, isCountIn: true)
            countInLeft -= 1
            nextStartBeat = plan.endBeat
            return plan
        }

        if latestBarEndedALoop { completeLoop() }
        let next = upcoming()
        position = next.position
        restartsChain = false
        queuedBoxID = nil
        currentBoxID = next.boxID
        var plan = plan(boxID: next.boxID, barIndex: nextBarIndex, isCountIn: false)
        if let position = next.position {
            plan.chainEntryID = position.entryID
            plan.repeatIndex = position.barsPlayed - 1
            plan.repeatCount = next.repeatCount
        }
        nextBarIndex += 1
        nextStartBeat = plan.endBeat
        return plan
    }

    private func upcoming() -> UpcomingBar {
        if mode == .chain, let next = ChainPosition.next(after: restartsChain ? nil : position, in: song) {
            return next
        }
        let wanted = queuedBoxID ?? currentBoxID
        let boxID = (song.box(wanted) ?? song.boxes.first)?.id ?? wanted
        return UpcomingBar(boxID: boxID, position: nil, wrapped: false)
    }

    /// A missing box, or one with an unsupported meter, is planned as 4/4: a bar whose length is not
    /// positive and finite would stall the beat line. The tempo is kept within `Limits.bpm` for the same reason.
    private func plan(boxID: UUID, barIndex: Int, isCountIn: Bool) -> BarPlan {
        let box = song.box(boxID)
        var meter = Meter(4, 4)
        if let box, box.meter.isValid { meter = box.meter }
        let wantedBPM = box?.bpmOverride.map { $0 + trainerIncrease } ?? trainedSongBPM
        let bpm = wantedBPM.isFinite ? wantedBPM.clamped(to: Limits.bpm) : 100
        return BarPlan(barIndex: barIndex, startBeat: nextStartBeat, boxID: boxID, meter: meter, bpm: bpm,
                       isCountIn: isCountIn, trainerIncrease: trainerIncrease)
    }

    // MARK: Tempo trainer

    /// The song's tempo plus the increase, landing exactly on the target. Between some tempos (39.9 and 121.3, say) no
    /// increase exists whose rounded sum is the target: one misses it just below, the next one just above.
    private var trainedSongBPM: Double {
        let bpm = song.bpm + trainerIncrease
        let target = song.tempoTrainer.targetBPM
        return trainerIncrease > 0 && abs(bpm - target) <= target.ulp ? target : bpm
    }

    /// A bar from outside the chain is a loop of its own. In the chain, a loop is a pass from the first entry to the
    /// end, whatever is going to play after it.
    private var latestBarEndedALoop: Bool {
        guard nextBarIndex > 0 else { return false }
        guard let position else { return true }
        return position.isWholePass && ChainPosition.next(after: position, in: song)?.wrapped == true
    }

    private mutating func completeLoop() {
        let trainer = song.tempoTrainer
        guard trainer.isOn else {
            loops = 0
            return
        }
        loops += 1
        guard loops >= max(trainer.everyLoops, 1) else { return }
        loops = 0
        guard trainer.stepBPM.isFinite, trainer.stepBPM > 0, trainer.targetBPM.isFinite,
              song.bpm.isFinite else { return }
        // The last step is shortened to land on the target. If the song is already past it, the tempo stays.
        let next = min(trainerIncrease + trainer.stepBPM, trainer.targetBPM - song.bpm)
        if next > trainerIncrease { trainerIncrease = next }
    }
}

private struct UpcomingBar {
    var boxID: UUID
    /// Nil if the bar does not come from the chain.
    var position: ChainPosition?
    /// How many bars in a row the chain entry plays; 1 if the bar does not come from the chain.
    var repeatCount = 1
    /// Whether the end of the chain was passed to get here.
    var wrapped: Bool
}

/// A place in the song's chain. Only entries whose box exists ("playable" ones) are seen or counted, so a song with
/// entries for deleted boxes behaves as if they had been removed.
private struct ChainPosition {
    private(set) var entryID: UUID
    /// Index among the playable entries. It says where to carry on if the entry itself is deleted.
    private var index: Int
    /// Bars of the entry played so far.
    private(set) var barsPlayed: Int
    /// Whether this pass through the chain began at the first entry.
    private(set) var isWholePass: Bool

    private init(entryID: UUID, index: Int, barsPlayed: Int, isWholePass: Bool) {
        self.entryID = entryID
        self.index = index
        self.barsPlayed = barsPlayed
        self.isWholePass = isWholePass
    }

    /// Just before the box's first entry. Nil if it has none.
    init?(startingAt boxID: UUID, in song: Song) {
        guard let index = Self.playableIndex(in: song, where: { $0.boxID == boxID }),
              let entry = Self.playable(at: index, in: song) else { return nil }
        self.init(entryID: entry.id, index: index, barsPlayed: 0, isWholePass: index == 0)
    }

    /// The bar after `position`, or the first of the chain if that is nil. Nil if the chain has nothing to play.
    static func next(after position: ChainPosition?, in song: Song) -> UpcomingBar? {
        var index = 0
        if var position {
            index = position.index
            if let entry = position.refresh(in: song) {
                let repeats = max(entry.repeats, 1)
                if position.barsPlayed < repeats {
                    position.barsPlayed += 1
                    return UpcomingBar(boxID: entry.boxID, position: position, repeatCount: repeats, wrapped: false)
                }
                index = position.index + 1
            }
        }
        var wrapped = false
        var entry = playable(at: index, in: song)
        if entry == nil, index > 0 {
            index = 0
            wrapped = true
            entry = playable(at: 0, in: song)
        }
        guard let entry else { return nil }
        let next = ChainPosition(entryID: entry.id, index: index, barsPlayed: 1,
                                 isWholePass: position == nil || wrapped || position?.isWholePass == true)
        return UpcomingBar(boxID: entry.boxID, position: next, repeatCount: max(entry.repeats, 1), wrapped: wrapped)
    }

    /// Finds the entry again in an edited song. If it is gone this returns nil and changes nothing, so it can still be
    /// found if the edit is undone before the next bar.
    @discardableResult
    mutating func refresh(in song: Song) -> ChainEntry? {
        // Looking at the known index first also keeps a chain with duplicate entry ids moving.
        if let entry = Self.playable(at: index, in: song), entry.id == entryID { return entry }
        let id = entryID
        guard let found = Self.playableIndex(in: song, where: { $0.id == id }) else { return nil }
        index = found
        return Self.playable(at: found, in: song)
    }

    private static func playable(at wanted: Int, in song: Song) -> ChainEntry? {
        var passed = 0
        for entry in song.chain where song.box(entry.boxID) != nil {
            if passed == wanted { return entry }
            passed += 1
        }
        return nil
    }

    private static func playableIndex(in song: Song, where matches: (ChainEntry) -> Bool) -> Int? {
        var passed = 0
        for entry in song.chain where song.box(entry.boxID) != nil {
            if matches(entry) { return passed }
            passed += 1
        }
        return nil
    }
}
