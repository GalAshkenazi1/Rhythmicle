import DrumCore
import Foundation

public enum TransportCommand: Sendable {
    /// Starts from the current box in jam mode (or the one queued while stopped), from the top of the chain in chain mode.
    /// While playing, starts again.
    case start
    /// Starts from this box in either mode. In chain mode that is the box's first chain entry.
    case startAt(boxID: UUID, countIn: Bool)
    /// No new hits; sounding ones ring out. Drops the queued box and resets the tempo trainer.
    case stop
    /// While playing: the box that takes over at the next bar line, in jam mode. The same box again cancels it.
    case queue(UUID)
    /// While stopped: makes this the current box, and keeps the mode. To begin with it in chain mode too, use `startAt`.
    /// Ignored while playing.
    case select(UUID)
    case setMode(PlayMode)
}

/// Turns a song into sound, sample by sample. Live playback, export and MIDI timing all come from here.
///
/// Use it from one thread at a time: nothing in here is synchronised. After `init`, no call allocates, frees, locks or
/// traps, whatever is in the song, provided that the sinks do not either, the retire sinks are set, and no box has more
/// than 1,024 hits (a valid one has at most 256).
///
/// Each bar's frames are counted from the bar's own start, so rounding never adds up, and the result does not depend on
/// how the time is cut into blocks. (Only when the retire sinks get something can depend on that.)
///
/// There is no limiter: the output is the plain sum of all voices and can exceed ±1. Whoever uses it has to leave
/// headroom or limit it.
public final class Renderer {
    /// The bar being played.
    private struct Bar {
        var plan: BarPlan
        var start: Int64
        /// The first frame of the next bar. Always after `start`.
        var end: Int64
        var framesPerBeat: Double

        init(_ plan: BarPlan, start: Int64, sampleRate: Double) {
            self.plan = plan
            self.start = start
            framesPerBeat = sampleRate * 60 / plan.bpm
            end = start + max(Int64((plan.lengthBeats * framesPerBeat).rounded()), 1)
        }

        func frame(of beat: Double) -> Int64 {
            min(start + Int64(((beat - plan.startBeat) * framesPerBeat).rounded()), end - 1)
        }

        func beat(at frame: Int64) -> Double {
            plan.startBeat + Double(frame - start) / framesPerBeat
        }
    }

    private let sampleRate: Double
    private let maxFramesPerBlock: Int64

    private var song: Song
    /// The song that still has the playing box, if an edit has deleted it. Plays the rest of the bar.
    private var barSong: Song?
    private var transport: Transport
    private var isPlaying = false
    /// Nil while stopped, and between `start` and the first block.
    private var bar: Bar?
    /// The one that ended where `bar` starts. Latency makes it heard for a while longer.
    private var previousBar: PlayedBar?
    private var played = PlayedHits()
    private var events = ContiguousArray<ScheduledEvent>()

    private var voices: VoicePool
    private var kit: ResolvedKit
    /// The kit before `kit`, while voices still play from it.
    private var previousKit: ResolvedKit?
    /// Waits for `previousKit` to fall silent. Nil whenever `previousKit` is. Only for direct use: `RenderBridge` asks
    /// `canReplaceKit` first and keeps the next kit in its queue.
    private var pendingKit: ResolvedKit?

    /// Takes each replaced song and kit exactly once, on the render thread, when nothing in here uses it any more. It is
    /// handed over as the renderer's last reference, for the sink to move on; what the sink drops is freed right there.
    /// Without a sink it is simply dropped.
    public var retireSong: ((consuming Song) -> Void)?
    public var retireKit: ((consuming ResolvedKit) -> Void)?

    /// Called on the render thread for every hit and count-in click, in the order of their frames. The second value is
    /// the frame within the block being rendered.
    public var eventSink: ((ScheduledEvent, Int) -> Void)?

    /// Where playback was at the first frame of the latest block. A stop shows at once. While stopped the beat and tempo
    /// are 0 and the box is the one that jam mode would go on with.
    public private(set) var position = PlaybackPosition.stopped
    /// Whether there is nothing more to hear: stopped, and every voice has ended.
    public var isSilent: Bool { !isPlaying && voices.count == 0 }
    /// Counts on while stopped.
    public private(set) var framesRendered: Int64 = 0

    /// Not for the render thread.
    ///
    /// - Parameters:
    ///   - kit: Must be made for `sampleRate`.
    ///   - maxFramesPerBlock: The most that is worked out in one go. Larger blocks are fine; they take several goes.
    public init(sampleRate: Double, song: Song, kit: ResolvedKit, maxVoices: Int = 64, maxFramesPerBlock: Int = 4096) {
        precondition((1...1_000_000).contains(sampleRate), "Unsupported sample rate")
        precondition(kit.sampleRate == sampleRate, "The kit was made for another sample rate")
        self.sampleRate = sampleRate
        self.maxFramesPerBlock = Int64(max(maxFramesPerBlock, 1))
        self.song = song
        self.kit = kit
        transport = Transport(song: song)
        voices = VoicePool(capacity: maxVoices, fadeLength: Int((0.005 * sampleRate).rounded()))
        events.reserveCapacity(1024)
        updatePosition(hostTimeSeconds: 0)
    }

    // MARK: Commands

    public func handle(_ command: TransportCommand) {
        switch command {
        case .start:
            // A queued box is taken over only from a stopped state; a restart repeats what is playing.
            let box = isPlaying ? transport.currentBoxID : transport.queuedBoxID ?? transport.currentBoxID
            // With no boxes the chain has no top, and `Transport` would have to make up an id.
            let startsChain = transport.mode == .chain && !song.boxes.isEmpty
            start(from: startsChain ? nil : box, countIn: true)
        case .startAt(let boxID, let countIn):
            start(from: boxID, countIn: countIn)
        case .stop:
            stop()
        case .queue(let boxID):
            transport.queue(boxID: boxID)
        case .select(let boxID):
            guard !isPlaying, song.box(boxID) != nil else { return }
            rest(on: boxID)
        case .setMode(let mode):
            transport.setMode(mode)
        }
    }

    private func start(from boxID: UUID?, countIn: Bool) {
        transport = Transport(song: song, mode: transport.mode, startBoxID: boxID, includeCountIn: countIn)
        isPlaying = true
        bar = nil
        previousBar = nil
        releaseBarSong()
    }

    private func stop() {
        isPlaying = false
        bar = nil
        previousBar = nil
        rest(on: transport.currentBoxID)
        releaseBarSong()
        updatePosition(hostTimeSeconds: position.hostTimeSeconds)
    }

    /// Only while stopped. A new transport has no queue and no trainer increase. Made in jam mode, so that it keeps the box
    /// even if that is not in the chain.
    private func rest(on boxID: UUID) {
        let mode = transport.mode
        transport = Transport(song: song, startBoxID: boxID)
        transport.setMode(mode)
    }

    // MARK: Songs

    /// Takes over an edited song, or another one, from the next frame on. The current bar keeps its length and tempo. Its
    /// hits come from the new song, except that none is played twice and none is played late. If the new song lacks the
    /// playing box, the bar is finished from the latest song that had it. May be called any number of times in a bar.
    public func replaceSong(_ newSong: consuming Song) {
        swap(&song, &newSong)
        // From here on `newSong` is the old one.
        transport.update(song: song)
        if settleRestOfBar(old: newSong) {
            barSong = newSong
        } else {
            retire(newSong)
        }
    }

    /// Settles who plays the rest of the bar after `song` has been replaced. Returns whether it is the old song, which
    /// then has to be kept. All copies made here are gone when this returns, so that the old song can be retired.
    private func settleRestOfBar(old: Song) -> Bool {
        guard let bar, framesRendered < bar.end, !bar.plan.isCountIn else {
            releaseBarSong()
            return false
        }
        let boxID = bar.plan.boxID
        if let newBox = song.box(boxID) {
            if let oldBox = barSong?.box(boxID) ?? old.box(boxID) { played.move(from: oldBox, to: newBox) }
            releaseBarSong()
            return false
        }
        return barSong == nil && old.box(boxID) != nil
    }

    // Here and below, values are passed to a sink with `consume`. Without it the compiler may keep a copy until the sink
    // has returned, and by then another thread can have freed the rest: the last release would happen here.

    private func releaseBarSong() {
        if let old = barSong.take() { retire(consume old) }
    }

    private func retire(_ song: consuming Song) {
        retireSong?(song)
    }

    // MARK: Kits

    /// False while voices still play from the previous kit.
    public var canReplaceKit: Bool { previousKit == nil }

    /// New hits use the new kit; sounding voices finish with the one they started on.
    ///
    /// At most two kits sound at a time. If this is called while `canReplaceKit` is false and both are sounding, the new
    /// kit waits until the older one has fallen silent, and the current kit goes on until then. Only the latest kit
    /// waits; one that loses its place is retired unused. A kit made for another sample rate would play out of tune, so it
    /// is retired at once and nothing changes.
    public func replaceKit(_ newKit: consuming ResolvedKit) {
        guard newKit.sampleRate == sampleRate else {
            retire(newKit)
            return
        }
        if pendingKit != nil || (previousKit != nil && voices.isPlaying(previousKit: false)) {
            let skipped = pendingKit.take()
            pendingKit = newKit
            if let skipped { retire(consume skipped) }
        } else {
            install(newKit)
        }
    }

    /// Only while the previous or the current kit is silent.
    private func install(_ newKit: consuming ResolvedKit) {
        swap(&kit, &newKit)
        if voices.isPlaying(previousKit: false) {
            voices.currentKitBecamePrevious()
            previousKit = newKit
        } else {
            retire(newKit)
        }
    }

    private func releaseSilentKits() {
        guard previousKit != nil else { return }
        if !voices.isPlaying(previousKit: true), let silent = previousKit.take() { retire(consume silent) }
        if previousKit == nil || !voices.isPlaying(previousKit: false), let next = pendingKit.take() {
            install(consume next)
        }
    }

    private func retire(_ kit: consuming ResolvedKit) {
        retireKit?(kit)
    }

    // MARK: Rendering

    /// Overwrites `out` with the next `frameCount` frames. With none to render, nothing changes.
    ///
    /// - Parameter hostTimeSeconds: When the first of them goes to the output; only passed on in `position`.
    public func render(frameCount: Int, into out: UnsafeMutablePointer<Float>, hostTimeSeconds: Double = 0) {
        guard frameCount > 0 else { return }
        out.update(repeating: 0, count: frameCount)
        let blockStart = framesRendered
        let blockEnd = blockStart + Int64(frameCount)

        beginBarIfDue()
        updatePosition(hostTimeSeconds: hostTimeSeconds)
        while framesRendered < blockEnd {
            beginBarIfDue()
            // At least one frame, because a bar that is over has just been replaced.
            let end = min(blockEnd, framesRendered + maxFramesPerBlock, bar?.end ?? .max)
            var mixed = framesRendered
            if let bar {
                collectEvents(of: bar, in: framesRendered..<end)
                for index in events.indices {
                    let event = events[index]
                    let frame = bar.frame(of: event.beat)
                    guard frame >= framesRendered, frame < end, event.gain.isFinite, played.insert(event)
                    else { continue }
                    mix(mixed..<frame, into: out + Int(mixed - blockStart))
                    mixed = frame
                    play(event)
                    eventSink?(event, Int(frame - blockStart))
                }
            }
            mix(mixed..<end, into: out + Int(mixed - blockStart))
            framesRendered = end
        }
        releaseSilentKits()
    }

    /// At the last moment, so that commands given just before a bar line still count for the bar behind it.
    private func beginBarIfDue() {
        guard isPlaying else { return }
        if let bar, framesRendered < bar.end { return }
        previousBar = bar.map {
            PlayedBar(boxID: $0.plan.boxID, startBeat: $0.plan.startBeat, lengthBeats: $0.plan.lengthBeats,
                      bpm: $0.plan.bpm, isCountIn: $0.plan.isCountIn,
                      trainerIncrease: $0.plan.trainerIncrease)
        }
        bar = Bar(transport.nextBar(), start: framesRendered, sampleRate: sampleRate)
        played.removeAll()
        releaseBarSong()
    }

    /// The beat window is a frame wider than `frames` on both sides. The caller goes by each event's exact frame, which
    /// depends only on its bar; the window, rounded differently, could lose a hit on its edge.
    private func collectEvents(of bar: Bar, in frames: Range<Int64>) {
        events.removeAll(keepingCapacity: true)
        let first = bar.beat(at: frames.lowerBound - 1), last = bar.beat(at: frames.upperBound + 1)
        guard first < last else { return }
        if let barSong {
            Scheduler.events(for: bar.plan, in: first..<last, song: barSong, into: &events)
        } else {
            Scheduler.events(for: bar.plan, in: first..<last, song: song, into: &events)
        }
    }

    private func mix(_ frames: Range<Int64>, into out: UnsafeMutablePointer<Float>) {
        guard !frames.isEmpty else { return }
        voices.mix(frames: Int(frames.upperBound - frames.lowerBound), into: out, kit: kit, previousKit: previousKit)
    }

    private func play(_ event: ScheduledEvent) {
        // Here, not only at the end of a block, so that a waiting kit takes over with the same hit in any block size.
        releaseSilentKits()
        if event.voice == .closedHat || event.voice == .pedalHat { voices.chokeOpenHats() }
        // A missing sound must not push a sounding one out of the pool.
        guard let sample = kit.sample(for: event.voice), !sample.frames.isEmpty else { return }
        voices.start(event.voice, gain: event.gain)
    }

    private func updatePosition(hostTimeSeconds: Double) {
        var new = PlaybackPosition.stopped
        new.hostTimeSeconds = hostTimeSeconds
        new.mode = transport.mode
        new.queuedBoxID = transport.queuedBoxID
        if let bar {
            new.isPlaying = true
            new.absoluteBeat = bar.beat(at: framesRendered)
            new.barStartBeat = bar.plan.startBeat
            new.barLengthBeats = bar.plan.lengthBeats
            new.bpm = bar.plan.bpm
            new.boxID = bar.plan.boxID
            new.isCountIn = bar.plan.isCountIn
            new.chainEntryID = bar.plan.chainEntryID
            new.repeatIndex = bar.plan.repeatIndex
            new.repeatCount = bar.plan.repeatCount
            new.trainerIncrease = bar.plan.trainerIncrease
            new.previousBar = previousBar
        } else {
            // The current box may have been deleted since the stop.
            new.boxID = (song.box(transport.currentBoxID) ?? song.boxes.first)?.id
        }
        position = new
    }
}
