import AVFAudio
import DrumAudio
import DrumCore
import Foundation
import Observation

/// Playback as the rest of the app sees it. Owns the audio engine and replaces it when the output changes.
///
/// `play` can be called at any time: it starts the engine if need be, and the first beat waits until the kit is ready.
@MainActor @Observable final class EngineController {
    /// Makes a kit for exactly this sample rate. Runs in the background, and again when the rate changes.
    typealias KitSource = @Sendable (_ sampleRate: Double) -> ResolvedKit

    /// One engine and what it plays, always replaced as a whole.
    private struct Playback {
        let engine: AVAudioEngine
        let bridge: RenderBridge
        let output: AudioOutput
        let observer: any NSObjectProtocol
    }

    private(set) var isRunning = false
    /// From `play` until `stop`, also while the kit is still being made.
    private(set) var isPlaying = false
    /// Why there is no sound, in words for the user. `play` tries again.
    private(set) var problem: String?
    /// In seconds.
    private(set) var latency: (output: Double, ioBuffer: Double) = (0, 0)
    var mixWithOthers = false {
        didSet { if mixWithOthers != oldValue { updateSession() } }
    }

    @ObservationIgnored private let monitor: any AudioOutputMonitoring
    @ObservationIgnored private var playback: Playback?
    @ObservationIgnored private var song: Song
    /// Commands without an engine or a kit to play them with yet. Songs need no such list: the latest is in `song`.
    @ObservationIgnored private var waitingCommands: [TransportCommand] = []
    @ObservationIgnored private var lastPosition = PlaybackPosition.stopped

    @ObservationIgnored private let kitMaker = KitMaker()
    @ObservationIgnored private var kitSource: KitSource
    /// The latest kit that was finished. Perhaps not from `kitSource` yet.
    @ObservationIgnored private var kit: ResolvedKit?
    @ObservationIgnored private var isKitCurrent = false

    /// Set while another app or a call has the output.
    @ObservationIgnored private var interruption: (wasPlaying: Bool, outputLost: Bool)?
    @ObservationIgnored private var outputCheck: Task<Void, Never>?

    /// Engines out of use. An audio callback that is just ending may still hold on to one; freed too early, the last
    /// reference to its songs and samples would go on the audio thread.
    @ObservationIgnored private var replaced: [(playback: Playback, at: ContinuousClock.Instant)] = []
    @ObservationIgnored private var timer: Timer?

    /// - Parameter kit: Work on it starts at once, so that it is usually ready for the first `play`.
    init(song: Song, kit: @escaping KitSource, monitor: any AudioOutputMonitoring = AudioSessionManager()) {
        self.song = song
        kitSource = kit
        self.monitor = monitor
        monitor.onEvent = { [weak self] in self?.handle($0) }
        requestKit()
    }

    // MARK: Transport

    /// Starts the engine, silent until `play`. Does nothing if it runs already.
    func start() throws {
        if let playback, playback.engine.isRunning, playback.output == monitor.output { return }
        do {
            try rebuild()
        } catch {
            fail(error)
            throw error
        }
    }

    /// If that fails, `problem` says why.
    func play() {
        guard (try? start()) != nil else { return }
        isPlaying = true
        send(.start)
    }

    func stop() {
        interruption?.wasPlaying = false
        isPlaying = false
        send(.stop)
    }

    func queue(boxID: UUID) { send(.queue(boxID)) }

    func setMode(_ mode: PlayMode) { send(.setMode(mode)) }

    /// Where playback is, for drawing.
    func currentPosition() -> PlaybackPosition {
        var position = playback?.bridge.position() ?? lastPosition
        // A stopped engine would go on reporting its last block.
        if !isPlaying { position.isPlaying = false }
        return position
    }

    private func send(_ command: TransportCommand) {
        waitingCommands.append(command)
        sendWaitingCommands()
    }

    private func sendWaitingCommands() {
        guard let playback, kit != nil else { return }
        for command in waitingCommands { playback.bridge.send(command) }
        waitingCommands.removeAll()
    }

    // MARK: Song and kit

    func apply(song: Song) {
        self.song = song
        playback?.bridge.publish(song: song)
    }

    /// The kit in use plays on until the new one is ready.
    func apply(kit: @escaping KitSource) {
        kitSource = kit
        isKitCurrent = false
        requestKit()
    }

    private func requestKit() {
        // Before there is an engine this is a good guess. If it is wrong, or there is none, `rebuild` asks again.
        let sampleRate = playback?.bridge.sampleRate ?? monitor.output.sampleRate
        guard sampleRate > 0 else { return }
        kitMaker.make(kitSource, sampleRate: sampleRate) { [weak self] in self?.use($0) }
    }

    private func use(_ kit: ResolvedKit) {
        self.kit = kit
        isKitCurrent = true
        guard let playback else { return }
        assert(kit.sampleRate == playback.bridge.sampleRate, "A kit source has to keep to the sample rate it is given")
        playback.bridge.publish(kit: kit)
        sendWaitingCommands()
    }

    // MARK: Engine

    /// Makes a new engine for the present output. It goes on where the old one was.
    private func rebuild() throws {
        tearDown()
        try monitor.activate(mixWithOthers: mixWithOthers)
        let output = monitor.output
        let engine = AVAudioEngine()
        // The engine's word counts, not the session's: they can differ (they do in the simulator), and then everything
        // would be resampled on its way out.
        let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard sampleRate > 0 else { throw EngineError.noOutput }

        if kit?.sampleRate != sampleRate {
            kit = nil
            isKitCurrent = false
        }
        let noKit = Kit(id: "", name: "", samples: [:])
        let bridge = RenderBridge(
            sampleRate: sampleRate, song: song,
            kit: kit ?? ResolvedKit(noKit, fallback: nil, sampleRate: sampleRate))
        let node = bridge.makeSourceNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: bridge.format)
        // Sent on a thread of the engine's own, which must not be kept waiting.
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.handle(.outputMayHaveChanged) }
            }
        }
        let new = Playback(engine: engine, bridge: bridge, output: output, observer: observer)
        startTimer()
        do {
            try engine.start()
        } catch {
            retire(new)
            throw error
        }
        playback = new
        isRunning = true
        interruption = nil
        problem = nil
        latency = monitor.latency
        if !isKitCurrent { requestKit() }
        sendWaitingCommands()
    }

    private func tearDown() {
        guard let old = playback.take() else { return }
        isRunning = false
        retire(old)
        let position = old.bridge.finish()
        // What was still waiting here is newer than that.
        waitingCommands = Self.commands(toGoOnFrom: position) + waitingCommands
        lastPosition = position
    }

    private func retire(_ old: Playback) {
        NotificationCenter.default.removeObserver(old.observer)
        old.engine.stop()
        replaced.append((old, .now))
    }

    /// Brings a new transport to the same box and mode, at the start of the box and without a count-in.
    static func commands(toGoOnFrom position: PlaybackPosition) -> [TransportCommand] {
        var commands = [TransportCommand.setMode(position.mode)]
        if let boxID = position.boxID { commands.append(.startAt(boxID: boxID, countIn: false)) }
        if !position.isPlaying { commands.append(.stop) }
        if let queued = position.queuedBoxID { commands.append(.queue(queued)) }
        return commands
    }

    private func fail(_ error: any Error) {
        stop()
        let reason = (error as? EngineError)?.errorDescription ?? "Another app or a call may be using it."
        problem = "Rythmicle couldn't start the sound. \(reason) Please try again. (Code \((error as NSError).code))"
    }

    private func updateSession() {
        guard playback != nil else { return }
        do {
            try monitor.activate(mixWithOthers: mixWithOthers)
        } catch {
            fail(error)
        }
    }

    // MARK: Housekeeping

    /// In the common modes, so that it also fires while the user drags something.
    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.tidyUp() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tidyUp() {
        playback?.bridge.drainRetired()
        replaced.removeAll { $0.at.duration(to: .now) > .seconds(1) }
        if playback == nil, replaced.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }

    // MARK: System events

    private func handle(_ event: AudioEvent) {
        switch event {
        case .outputLost:
            // Right now, or the beat would come out of the speaker.
            react(outputLost: true)
            checkOutputSoon()
        case .outputMayHaveChanged:
            checkOutputSoon()
        case .interruptionBegan(let outputLost):
            let new = (wasPlaying: isPlaying || interruption?.wasPlaying == true,
                       outputLost: outputLost || interruption?.outputLost == true)
            stop()
            tearDown()
            interruption = new
        case .interruptionEnded(let shouldResume):
            guard let ended = interruption.take() else { return }
            if PlaybackRules.resumesAfterInterruption(wasPlaying: ended.wasPlaying, outputLost: ended.outputLost,
                                                      systemAllows: shouldResume) { play() }
        case .servicesReset:
            if playback != nil { rebuildAndGoOn() }
        }
    }

    /// One change of output brings several notifications, in any order. That the old one was lost may come last, and
    /// until then the new one must stay silent; so this waits a moment. The system has stopped the engine meanwhile.
    private func checkOutputSoon() {
        guard outputCheck == nil else { return }
        outputCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            self?.outputCheck = nil
            self?.react(outputLost: false)
        }
    }

    private func react(outputLost: Bool) {
        if outputLost { interruption?.outputLost = true }
        // During an interruption the engine has to stay off. The next one is made for whatever output there is then.
        guard interruption == nil, let playback else { return }
        switch PlaybackRules.reaction(outputLost: outputLost, before: playback.output, now: monitor.output,
                                      engineRuns: playback.engine.isRunning) {
        case .ignore: latency = monitor.latency
        case .stop: stop()
        case .rebuild: rebuildAndGoOn()
        }
    }

    private func rebuildAndGoOn() {
        do {
            try rebuild()
        } catch {
            // Nobody is waiting for sound while stopped, and the next `play` tries again.
            if isPlaying { fail(error) }
        }
    }

    /// For tests that listen in.
    var engineInUse: AVAudioEngine? { playback?.engine }
}

enum EngineError: LocalizedError {
    case noOutput

    var errorDescription: String? { "There is no speaker or headphone to play on." }
}
