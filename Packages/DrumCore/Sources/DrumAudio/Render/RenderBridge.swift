import AVFAudio
import DrumCore
import Synchronization

/// A hit and when it is heard.
public struct TimedEvent: Sendable {
    public var event: ScheduledEvent
    public var hostTimeSeconds: Double

    public init(event: ScheduledEvent, hostTimeSeconds: Double) {
        self.event = event
        self.hostTimeSeconds = hostTimeSeconds
    }
}

/// Connects the main thread, which edits, to the audio thread, which renders. Neither ever waits for the other.
///
/// Everything crosses in queues. What the renderer no longer needs comes back in queues too, so that it is freed on the
/// main thread. For the same reason the audio thread must never own the last reference to a bridge: whoever takes one
/// out of use keeps it until no audio callback can be running any more.
///
/// The latest song and kit always arrive, in the end: if their queue is full, they wait here for the next `publish`,
/// `send` or `drainRetired`. Commands never overtake a song or kit that was published before them.
public final class RenderBridge: @unchecked Sendable {
    public let sampleRate: Double
    /// Hits on their way to the MIDI thread, count-in clicks left out. If nobody takes them the queue fills up and later
    /// ones are dropped, so a new reader should first throw away what is old.
    public let midiEvents = SPSCQueue<TimedEvent>(capacity: 1_024)

    private let commands = SPSCQueue<TransportCommand>(capacity: 64)
    private let songs = SPSCQueue<Song>(capacity: 8)
    private let kits = SPSCQueue<ResolvedKit>(capacity: 4)
    /// Larger than what can be on its way at any time, so that they only fill up if nobody empties them.
    let retiredSongs = SPSCQueue<Song>(capacity: 16)
    let retiredKits = SPSCQueue<ResolvedKit>(capacity: 8)
    private let mailbox = PositionMailbox()

    // Audio thread only, until `finish`.
    private let renderer: Renderer
    /// The host time of the block being rendered. In memory of its own, so that the event sink can read it without a
    /// reference to the bridge.
    private let blockTime: UnsafeMutablePointer<Double>

    // Main thread only.
    private var waitingSong: Song?
    private var waitingKit: ResolvedKit?
    private var waitingCommands: [TransportCommand] = []

    private let isRendering = Atomic<Bool>(false)
    private let isFinished = Atomic<Bool>(false)

    /// - Parameter kit: Must be made for `sampleRate`.
    public init(sampleRate: Double, song: Song, kit: ResolvedKit) {
        self.sampleRate = sampleRate
        renderer = Renderer(sampleRate: sampleRate, song: song, kit: kit)
        blockTime = .allocate(capacity: 1)
        blockTime.initialize(to: 0)

        // There is always room: see `takeSongs` and `takeKit`.
        renderer.retireSong = { [retiredSongs] (song: consuming Song) in _ = retiredSongs.push(consume song) }
        renderer.retireKit = { [retiredKits] (kit: consuming ResolvedKit) in _ = retiredKits.push(consume kit) }
        renderer.eventSink = { [midiEvents, blockTime] event, offset in
            guard event.ringIndex != ScheduledEvent.countInRingIndex else { return }
            let time = blockTime.pointee + Double(offset) / sampleRate
            _ = midiEvents.push(TimedEvent(event: event, hostTimeSeconds: time))
        }
    }

    deinit { blockTime.deallocate() }

    // MARK: Main thread

    public func send(_ command: TransportCommand) {
        waitingCommands.append(command)
        sendWaiting()
    }

    public func publish(song: Song) {
        waitingSong = song
        drainRetired()
    }

    /// A kit for another sample rate is ignored.
    public func publish(kit: ResolvedKit) {
        waitingKit = kit
        drainRetired()
    }

    /// Frees replaced songs and kits, and sends on what did not fit into the queues before. Call it about ten times a
    /// second.
    public func drainRetired() {
        while retiredSongs.pop() != nil {}
        while retiredKits.pop() != nil {}
        sendWaiting()
    }

    /// Where playback was at the start of the latest block.
    public func position() -> PlaybackPosition { mailbox.read() }

    /// Takes the bridge out of use: from now on it only renders silence. Returns where playback is, with every song and
    /// command carried out that the audio thread had not come to yet.
    public func finish() -> PlaybackPosition {
        isFinished.store(true, ordering: .sequentiallyConsistent)
        // The engine should have been stopped already; this makes sure. A block takes a few milliseconds at most, so after
        // a second the audio thread has died, and the rest must be left alone.
        var tries = 0
        while isRendering.load(ordering: .sequentiallyConsistent) {
            guard tries < 1_000 else { return position() }
            tries += 1
            usleep(1_000)
        }
        // Nobody renders any more, so this thread may. One frame is enough to bring the position up to date.
        renderer.eventSink = nil
        var frame: Float = 0
        repeat {
            drainRetired()
            renderBlock(frameCount: 1, into: &frame, hostTimeSeconds: blockTime.pointee)
        } while !waitingCommands.isEmpty || commands.count > 0
        return renderer.position
    }

    private func sendWaiting() {
        if songs.hasRoom(for: 1), let song = waitingSong.take() { _ = songs.push(consume song) }
        if kits.hasRoom(for: 1), let kit = waitingKit.take() { _ = kits.push(consume kit) }
        // A command may depend on the song before it.
        guard waitingSong == nil else { return }
        var sent = 0
        while sent < waitingCommands.count, commands.push(waitingCommands[sent]) { sent += 1 }
        waitingCommands.removeFirst(sent)
    }

    // MARK: Audio thread

    /// Overwrites `out` with the next `frameCount` frames, within ±1.
    ///
    /// - Parameter hostTimeSeconds: When the first of them will be heard.
    public func render(frameCount: Int, into out: UnsafeMutablePointer<Float>, hostTimeSeconds: Double) {
        // Both sides write their own flag and then read the other's, in one order for all threads. So `finish` sees that a
        // block is being rendered, or the block sees that it must not be.
        isRendering.store(true, ordering: .sequentiallyConsistent)
        if isFinished.load(ordering: .sequentiallyConsistent) {
            out.update(repeating: 0, count: frameCount)
        } else {
            renderBlock(frameCount: frameCount, into: out, hostTimeSeconds: hostTimeSeconds)
        }
        isRendering.store(false, ordering: .sequentiallyConsistent)
    }

    private func renderBlock(frameCount: Int, into out: UnsafeMutablePointer<Float>, hostTimeSeconds: Double) {
        // Counted first: whatever was published before these commands is in its queue by now. A command that arrives from
        // here on could belong to a song this block does not see, so it waits for the next one.
        let commandCount = commands.count
        let hasLatestSong = takeSongs()
        takeKit()
        if hasLatestSong {
            for _ in 0..<commandCount {
                if let command = commands.pop() { renderer.handle(command) }
            }
        }
        blockTime.pointee = hostTimeSeconds
        renderer.render(frameCount: frameCount, into: out, hostTimeSeconds: hostTimeSeconds)
        MasterStage.process(out, frameCount: frameCount)
        mailbox.write(renderer.position)
    }

    /// Besides its song the renderer keeps at most one more, which it may give back at any time. One place in the retired
    /// queue is therefore always left free for that. Returns false if a song had to be left waiting.
    private func takeSongs() -> Bool {
        while songs.count > 0 {
            guard retiredSongs.hasRoom(for: 2) else { return false }
            if let song = songs.pop() { renderer.replaceSong(consume song) }
        }
        return true
    }

    /// The renderer can only play two kits at a time. While it does, the newest waits in the queue and the ones it has
    /// overtaken are given back unused. As with songs, one place is kept for what the renderer may give back by itself.
    private func takeKit() {
        while kits.count > 1, retiredKits.hasRoom(for: 2) {
            if let skipped = kits.pop() { _ = retiredKits.push(consume skipped) }
        }
        guard renderer.canReplaceKit, retiredKits.hasRoom(for: 2), let kit = kits.pop() else { return }
        renderer.replaceKit(consume kit)
    }
}

// MARK: - Audio engine

extension RenderBridge {
    /// What the source node delivers, and has to be connected with: mono at this bridge's sample rate.
    public var format: AVAudioFormat {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            preconditionFailure("Unsupported sample rate")
        }
        return format
    }

    /// A node that plays this bridge. Made here and not in the app, because this module is always compiled with
    /// optimisation and without exclusivity checks, and the audio thread needs both.
    ///
    /// The node keeps the bridge alive. Keep the bridge a little longer than the node.
    public func makeSourceNode() -> AVAudioSourceNode {
        AVAudioSourceNode(format: format, renderBlock: makeRenderBlock())
    }

    func makeRenderBlock() -> AVAudioSourceNodeRenderBlock {
        // Worked out here, because the audio thread should not call Objective-C.
        let secondsPerTick = AVAudioTime.seconds(forHostTime: 1 << 40) / Double(1 << 40)
        return { [self] _, time, frameCount, buffers in
            guard let out = buffers.pointee.mBuffers.mData else { return noErr }
            let hostTime = time.pointee.mFlags.contains(.hostTimeValid) ? time.pointee.mHostTime : mach_absolute_time()
            render(frameCount: Int(frameCount), into: out.assumingMemoryBound(to: Float.self),
                   hostTimeSeconds: Double(hostTime) * secondsPerTick)
            return noErr
        }
    }
}
