import AVFAudio
import DrumCore
import Synchronization

/// A hit and when it goes to the output. It is heard one output latency later.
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
/// `send` or `drainRetired`. Commands never overtake a song that was published before them. They can overtake a kit: while
/// the sounds of two kits are still ringing, a third has to wait.
///
/// While nothing has to sound, a bridge can be parked. The audio thread then leaves it alone, and the main thread keeps it
/// up to date.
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

    /// What the event sink has to know about the block being rendered.
    private struct Block {
        var hostTimeSeconds = 0.0
        /// False while parked, when nobody hears it.
        var isHeard = true
    }

    // Audio thread only; main thread only while parked.
    private let renderer: Renderer
    /// In memory of its own, so that the event sink can read it without a reference to the bridge.
    private let block: UnsafeMutablePointer<Block>

    // Main thread only.
    private var waitingSong: Song?
    private var waitingKit: ResolvedKit?
    private var waitingCommands: [TransportCommand] = []
    /// Whether the main thread has taken over the renderer.
    private var hasRenderer = false

    private let isRendering = Atomic<Bool>(false)
    private let isParkedFlag = Atomic<Bool>(false)
    private let isSilentFlag = Atomic<Bool>(true)

    /// - Parameter kit: Must be made for `sampleRate`.
    public init(sampleRate: Double, song: Song, kit: ResolvedKit) {
        self.sampleRate = sampleRate
        renderer = Renderer(sampleRate: sampleRate, song: song, kit: kit)
        block = .allocate(capacity: 1)
        block.initialize(to: Block())

        // There is always room: see `takeSongs` and `takeKit`.
        renderer.retireSong = { [retiredSongs] (song: consuming Song) in _ = retiredSongs.push(consume song) }
        renderer.retireKit = { [retiredKits] (kit: consuming ResolvedKit) in _ = retiredKits.push(consume kit) }
        renderer.eventSink = { [midiEvents, block] event, offset in
            guard event.ringIndex != ScheduledEvent.countInRingIndex, block.pointee.isHeard else { return }
            let time = block.pointee.hostTimeSeconds + Double(offset) / sampleRate
            _ = midiEvents.push(TimedEvent(event: event, hostTimeSeconds: time))
        }
    }

    deinit { block.deallocate() }

    // MARK: Main thread

    public func send(_ command: TransportCommand) { send([command]) }

    /// While parked these are carried out in one go, so a start that is followed by a stop leaves no trace but the box.
    /// Do not leave playback started while parked: each further call would move it on by a frame.
    public func send(_ commands: [TransportCommand]) {
        waitingCommands += commands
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

    /// Whether there was nothing to hear any more at the end of the latest block.
    public var isSilent: Bool { isSilentFlag.load(ordering: .acquiring) }

    /// From now on the audio thread only gets silence, and everything sent here takes effect at once, so `position()` is
    /// exact and nothing piles up, whether an engine runs or not. Sounds that were still ringing are halted.
    ///
    /// Returns false if the audio thread hangs in the middle of a block. The output is silent then too, but the bridge is
    /// no longer of use.
    @discardableResult public func park() -> Bool {
        guard !hasRenderer else { return true }
        isParkedFlag.store(true, ordering: .sequentiallyConsistent)
        // A block takes a few milliseconds at most, so after a second the audio thread has died.
        var tries = 0
        while isRendering.load(ordering: .sequentiallyConsistent) {
            guard tries < 1_000 else { return false }
            tries += 1
            usleep(1_000)
        }
        hasRenderer = true
        block.pointee.isHeard = false
        sendWaiting()
        return true
    }

    /// Gives the renderer back to the audio thread.
    public func unpark() {
        guard hasRenderer else { return }
        block.pointee.isHeard = true
        hasRenderer = false
        isParkedFlag.store(false, ordering: .sequentiallyConsistent)
    }

    private func sendWaiting() {
        pushWaiting()
        guard hasRenderer else { return }
        // Nobody else renders now, so this thread does. One frame is enough for everything to take effect.
        var frame: Float = 0
        repeat {
            renderBlock(frameCount: 1, into: &frame, hostTimeSeconds: block.pointee.hostTimeSeconds)
            while retiredSongs.pop() != nil {}
            while retiredKits.pop() != nil {}
            pushWaiting()
        } while commands.count > 0 || songs.count > 0
    }

    private func pushWaiting() {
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
    /// - Parameter hostTimeSeconds: When the first of them goes to the output.
    public func render(frameCount: Int, into out: UnsafeMutablePointer<Float>, hostTimeSeconds: Double) {
        // Both sides write their own flag and then read the other's, in one order for all threads. So `park` sees that a
        // block is being rendered, or the block sees that it must not be.
        isRendering.store(true, ordering: .sequentiallyConsistent)
        if isParkedFlag.load(ordering: .sequentiallyConsistent) {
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
        block.pointee.hostTimeSeconds = hostTimeSeconds
        renderer.render(frameCount: frameCount, into: out, hostTimeSeconds: hostTimeSeconds)
        MasterStage.process(out, frameCount: frameCount)
        mailbox.write(renderer.position)
        isSilentFlag.store(renderer.isSilent, ordering: .releasing)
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
    /// What the source node delivers, and has to be connected with: the same sound on both channels, at this bridge's sample
    /// rate. Not mono: measured live in the iOS simulator, the engine's mixer plays that 3 dB quieter on each of two
    /// channels. (Rendering offline on the Mac it does not.)
    public var format: AVAudioFormat {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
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
            let channels = UnsafeMutableAudioBufferListPointer(buffers)
            guard let out = channels.first?.mData else { return noErr }
            let hostTime = time.pointee.mFlags.contains(.hostTimeValid) ? time.pointee.mHostTime : mach_absolute_time()
            render(frameCount: Int(frameCount), into: out.assumingMemoryBound(to: Float.self),
                   hostTimeSeconds: Double(hostTime) * secondsPerTick)
            for index in 1..<max(channels.count, 1) {
                channels[index].mData?.copyMemory(from: out, byteCount: Int(frameCount) * MemoryLayout<Float>.stride)
            }
            return noErr
        }
    }
}
