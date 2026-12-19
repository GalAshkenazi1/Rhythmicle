import AVFAudio
import DrumAudio
import DrumCore
import Foundation
import Observation

/// Playback as the rest of the app sees it. Decides when the audio engine starts, stops and is replaced.
///
/// `play` can be called at any time: it starts the engine if need be, and the first beat waits until the kit is ready.
/// A while after `stop`, once everything has rung out, the engine is switched off again.
@MainActor @Observable final class EngineController {
    typealias KitSource = KitMaker.Source

    private struct OutputChange {
        var deviceChanged = false
        /// The devices that the system gave a harmless reason for. It says nothing about any that follow.
        var explainedDevices: [String]?
    }

    private(set) var isRunning = false
    /// From `play` until `stop`, also while the kit or a new engine is still on its way.
    private(set) var isPlaying = false
    /// Why there is no sound, in words for the user. `play` tries again.
    private(set) var problem: String?
    /// In seconds.
    private(set) var latency: (output: Double, ioBuffer: Double) = (0, 0)
    var mixWithOthers = false {
        didSet { if mixWithOthers != oldValue { updateSession() } }
    }

    @ObservationIgnored private let monitor: any AudioOutputMonitoring
    @ObservationIgnored private let host: EngineHost
    @ObservationIgnored private var song: Song
    /// How playback has to start as soon as there are an engine and a kit. Until then the bridge is parked.
    @ObservationIgnored private var pendingStart: TransportCommand?

    /// The box the next play starts with, if the user has chosen one since the last.
    @ObservationIgnored private var selectedBoxID: UUID?
    @ObservationIgnored private let kitMaker: KitMaker

    /// Called with the present bridge when this is set, and with each new one before it plays; `latency` is up to date by
    /// then. For whoever reads `midiEvents`: those of an old bridge fall silent without a word.
    @ObservationIgnored var onBridgeChange: ((RenderBridge) -> Void)? {
        didSet { onBridgeChange?(host.bridge) }
    }

    /// Set while another app or a call has the output.
    @ObservationIgnored private var interruption: (wasPlaying: Bool, outputLost: Bool,
                                                   began: ContinuousClock.Instant)?
    /// What is known about an output change that has not been answered yet.
    @ObservationIgnored private var change: OutputChange?
    /// The answer to it, or a second try. Only one can be on its way.
    @ObservationIgnored private var nextStep: Task<Void, Never>?
    /// How often playback has been brought back on the same output without lasting. Keeps it from trying for ever.
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var attemptedOutput: AudioOutput?
    @ObservationIgnored private var engineStartedAt = ContinuousClock.now

    @ObservationIgnored private let idleDelay: Duration
    /// When the engine was started or playback stopped, whichever was later.
    @ObservationIgnored private var unusedSince = ContinuousClock.now
    @ObservationIgnored private var latencyReadAt = ContinuousClock.now

    // For tests.
    /// Called with each new engine, before it starts.
    @ObservationIgnored var willStart: ((AVAudioEngine) -> Void)?
    /// The engine's word counts, not the session's: they can differ (they do in the simulator), and then everything would
    /// be resampled on its way out.
    @ObservationIgnored var sampleRate: (AVAudioEngine) -> Double = {
        $0.outputNode.outputFormat(forBus: 0).sampleRate
    }
    var engineInUse: AVAudioEngine? { host.engine }

    /// - Parameter kit: Work on it starts at once, so that it is usually ready for the first `play`.
    init(song: Song, kit: @escaping KitSource, monitor: any AudioOutputMonitoring = AudioSessionManager(),
         idleDelay: Duration = .seconds(5)) {
        self.song = song
        kitMaker = KitMaker(source: kit)
        self.monitor = monitor
        self.idleDelay = idleDelay
        host = EngineHost(bridge: RenderBridge(sampleRate: 48_000, song: song, kit: Self.noSound(48_000)))
        host.onConfigurationChange = { [weak self] in self?.handle(.outputMayHaveChanged) }
        host.onTick = { [weak self] in self?.tick() }
        monitor.onEvent = { [weak self] in self?.handle($0) }
        kitMaker.onReady = { [weak self] in self?.use($0) }
        kitMaker.prepare(sampleRate: likelySampleRate)
    }

    deinit {
        // This may run on any thread.
        let host = host
        DispatchQueue.main.async { MainActor.assumeIsolated { host.close() } }
    }

    // MARK: Transport

    /// Starts the engine, silent until `play`. Does nothing if it runs already.
    func start() throws {
        try makeSureEngineRuns()
        goLive()
    }

    /// If that fails, `problem` says why.
    func play() {
        attempts = 0
        guard (try? makeSureEngineRuns()) != nil else { return }
        isPlaying = true
        // It may have been deleted since.
        let selected = selectedBoxID.flatMap { song.box($0)?.id }
        pendingStart = selected.map { .startAt(boxID: $0, countIn: true) } ?? .start
        goLive()
    }

    func stop() {
        interruption?.wasPlaying = false
        if isPlaying { host.bridge.send(.stop) }
        isPlaying = false
        pendingStart = nil
        unusedSince = .now
    }

    /// While stopped: the box to start with. Leaves the mode alone, and choosing it twice changes nothing. In chain mode
    /// the next play begins at the box's first chain entry. Ignored while playing.
    func select(boxID: UUID) {
        guard !isPlaying, song.box(boxID) != nil else { return }
        selectedBoxID = boxID
        host.bridge.send(.select(boxID))
    }

    /// While playing: the box that takes over at the next bar line. That leaves chain mode, and the same box again cancels
    /// it. While stopped there is nothing to wait for, so this selects.
    func queue(boxID: UUID) {
        guard isPlaying else { return select(boxID: boxID) }
        host.bridge.send(.queue(boxID))
    }

    /// Choosing chain mode means the chain from its top, so a box selected before that no longer counts.
    func setMode(_ mode: PlayMode) {
        if mode == .chain {
            selectedBoxID = nil
            if case .startAt(let boxID, let countIn) = pendingStart {
                pendingStart = countIn ? .start : .startAt(boxID: firstBoxOfChain ?? boxID, countIn: false)
            }
        }
        host.bridge.send(.setMode(mode))
    }

    private var firstBoxOfChain: UUID? { song.chain.first { song.box($0.boxID) != nil }?.boxID }

    /// Where playback is, for drawing.
    func currentPosition() -> PlaybackPosition {
        var position = host.bridge.position()
        if !isPlaying { position.isPlaying = false }
        return position
    }

    private func goLive() {
        guard host.isRunning, kitMaker.kit != nil, let start = pendingStart.take() else { return }
        var commands = [start]
        if case .startAt = start, let queued = host.bridge.position().queuedBoxID { commands.append(.queue(queued)) }
        selectedBoxID = nil
        host.bridge.unpark()
        host.bridge.send(commands)
    }

    // MARK: Song and kit

    func apply(song: Song) {
        self.song = song
        host.bridge.publish(song: song)
    }

    /// The kit in use plays on until the new one is ready.
    func apply(kit: @escaping KitSource) {
        kitMaker.change(to: kit, sampleRate: likelySampleRate)
    }

    /// Before the first engine the session's rate is a good guess. If it is wrong, `rebuild` asks again.
    private var likelySampleRate: Double {
        let guess = monitor.output.sampleRate
        return host.output == nil && guess > 0 ? guess : host.bridge.sampleRate
    }

    private func use(_ kit: ResolvedKit) {
        // If not, the next engine will ask for the right one.
        guard kit.sampleRate == host.bridge.sampleRate else { return }
        host.bridge.publish(kit: kit)
        goLive()
    }

    private static func noSound(_ sampleRate: Double) -> ResolvedKit {
        ResolvedKit(Kit(id: "", name: "", samples: [:]), fallback: nil, sampleRate: sampleRate)
    }

    // MARK: Engine

    /// On failure playback is stopped, and `problem` says why.
    private func makeSureEngineRuns() throws {
        if host.output == monitor.output {
            if host.isRunning { return }
            // If the same engine will not go on, a new one may.
            if host.isIdle, (try? wake()) != nil { return }
        }
        do {
            try rebuild()
        } catch {
            fail(error)
            throw error
        }
    }

    private func wake() throws {
        try monitor.activate(mixWithOthers: mixWithOthers)
        guard monitor.output == host.output else { throw EngineError.outputChanged }
        try host.wake()
        engineStarted()
    }

    /// Makes a new engine for the present output, in the same mode and box.
    ///
    /// Two things start afresh (spec §7): the tempo trainer's increase, and in chain mode the place in the chain, which
    /// becomes the first entry of the current box.
    private func rebuild() throws {
        discardEngine()
        try monitor.activate(mixWithOthers: mixWithOthers)
        let output = monitor.output
        let engine = AVAudioEngine()
        let sampleRate = sampleRate(engine)
        guard sampleRate > 0 else { throw EngineError.noOutput }
        kitMaker.prepare(sampleRate: sampleRate)

        let position = host.bridge.position()
        let bridge = RenderBridge(sampleRate: sampleRate, song: song,
                                  kit: kitMaker.kit ?? Self.noSound(sampleRate))
        var commands = [TransportCommand.setMode(position.mode)]
        if let boxID = position.boxID { commands.append(.select(boxID)) }
        if let queued = position.queuedBoxID { commands.append(.queue(queued)) }
        bridge.park()
        bridge.send(commands)
        try host.open(engine, bridge, output: output, willStart: willStart)
        engineStarted()
        onBridgeChange?(bridge)
    }

    private func engineStarted() {
        isRunning = true
        interruption = nil
        problem = nil
        change = nil
        cancelNextStep()
        engineStartedAt = .now
        unusedSince = .now
        readLatency()
    }

    /// Silent at once. If it was playing, it is now waiting to go on from the start of the current box.
    private func discardEngine() {
        guard host.engine != nil else { return }
        if engineStartedAt.duration(to: .now) > .seconds(2) { attempts = 0 }
        host.discardEngine()
        isRunning = false
        // Parked, so this is exact. Both must agree: a stop may not have reached the audio thread yet.
        let position = host.bridge.position()
        guard position.isPlaying else { return }
        if isPlaying, pendingStart == nil {
            pendingStart = position.boxID.map { .startAt(boxID: $0, countIn: false) } ?? .start
        }
        // A parked bridge must not be left playing. Stopping drops the queue.
        host.bridge.send([.stop] + (position.queuedBoxID.map { [.queue($0)] } ?? []))
    }

    private func fail(_ error: any Error) {
        stop()
        let reason = (error as? EngineError)?.errorDescription ?? "Another app or a call may be using it."
        problem = "Rhythmicle couldn't start the sound. \(reason) Please try again. (Code \((error as NSError).code))"
    }

    private func updateSession() {
        guard host.isRunning else { return }
        do {
            try monitor.activate(mixWithOthers: mixWithOthers)
        } catch {
            fail(error)
        }
    }

    private func readLatency() {
        latencyReadAt = .now
        let new = monitor.latency
        if new != latency { latency = new }
    }

    /// Ten times a second while the engine runs.
    private func tick() {
        guard !host.isIdle else { return }
        guard host.isRunning else {
            // The system has stopped the engine. It should have said so, but then nothing would ever bring it back.
            if !isPlaying { discardEngine() } else if nextStep == nil { handle(.outputMayHaveChanged) }
            return
        }
        // With Bluetooth it is only known some time after the start, and the system does not say when.
        if latencyReadAt.duration(to: .now) > .seconds(1) { readLatency() }
        if !isPlaying, host.bridge.isSilent, unusedSince.duration(to: .now) > idleDelay {
            host.goIdle()
            isRunning = false
            // Should the system take that for a change of output, no harm is done: nothing is playing.
            monitor.deactivate()
        }
    }

    // MARK: System events

    private func handle(_ event: AudioEvent) {
        switch event {
        case .outputLost:
            // The engine too, or what is still ringing would come out of the speaker.
            discardEngine()
            stop()
            interruption?.outputLost = true
            forgetChange()
        case .outputMayHaveChanged:
            outputMayHaveChanged(explained: nil)
        case .routeChanged(let explained):
            outputMayHaveChanged(explained: explained)
        case .interruptionBegan(let outputLost):
            let wasPlaying = isPlaying || interruption?.wasPlaying == true
            let wasLost = outputLost || interruption?.outputLost == true
            discardEngine()
            stop()
            forgetChange()
            interruption = (wasPlaying, wasLost, .now)
        case .interruptionEnded(let shouldResume, let stayedInFront):
            guard let ended = interruption.take() else { return }
            if PlaybackRules.resumesAfterInterruption(
                wasPlaying: ended.wasPlaying, outputLost: ended.outputLost, systemAllows: shouldResume,
                lasted: ended.began.duration(to: .now), stayedInFront: stayedInFront) { play() }
        case .servicesReset:
            forgetChange()
            discardEngine()
            goOn()
        }
    }

    private func outputMayHaveChanged(explained: [String]?) {
        // During an interruption there is no engine. The next one is made for whatever output there is then.
        guard interruption == nil, host.engine != nil || isPlaying else { return }
        if change == nil { change = OutputChange() }
        if let explained { change?.explainedDevices = explained }
        // Out of date as soon as the sound is somewhere else, even if it comes back there.
        if change?.explainedDevices != monitor.output.devices { change?.explainedDevices = nil }
        silenceNewDevice()
        waitForMoreNews()
    }

    /// Nothing may be heard on another device before it is clear that the old one was not lost.
    private func silenceNewDevice() {
        guard let output = host.output, output.devices != monitor.output.devices else { return }
        change?.deviceChanged = true
        discardEngine()
    }

    private func waitForMoreNews() {
        guard let change else { return }
        after(PlaybackRules.patience(deviceChanged: change.deviceChanged, isExplained: isExplained(change))) {
            $0.answerChange()
        }
    }

    private func isExplained(_ change: OutputChange) -> Bool {
        change.explainedDevices == monitor.output.devices
    }

    private func answerChange() {
        let deviceHadChanged = change?.deviceChanged == true
        silenceNewDevice()
        if let change, change.deviceChanged, !deviceHadChanged, !isExplained(change) {
            // Only visible now, so the wait for an explanation starts here.
            return waitForMoreNews()
        }
        change = nil
        guard host.engine != nil, let before = host.output else { return goOn() }
        let state: PlaybackRules.EngineState = host.isRunning ? .running : host.isIdle ? .idle : .stoppedBySystem
        switch PlaybackRules.reaction(before: before, now: monitor.output, engine: state, isPlaying: isPlaying) {
        case .ignore: readLatency()
        case .discard: discardEngine()
        case .rebuild: goOn()
        }
    }

    /// Plays on with a new engine, if it was playing. Right after a change the system sometimes refuses, or stops the new
    /// engine at once, so there is a second try before the user hears of it.
    private func goOn() {
        guard isPlaying else { return }
        // First, because it may find that the last attempt did last.
        discardEngine()
        if attemptedOutput != monitor.output {
            attemptedOutput = monitor.output
            attempts = 0
        }
        guard attempts < 2 else { return fail(EngineError.keepsStopping) }
        attempts += 1
        do {
            try rebuild()
            goLive()
        } catch {
            if attempts == 2 { return fail(error) }
            after(.milliseconds(500)) { $0.goOn() }
        }
    }

    private func forgetChange() {
        change = nil
        cancelNextStep()
    }

    private func cancelNextStep() {
        nextStep?.cancel()
        nextStep = nil
    }

    private func after(_ delay: Duration, _ step: @escaping (EngineController) -> Void) {
        nextStep?.cancel()
        nextStep = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            nextStep = nil
            step(self)
        }
    }
}

enum EngineError: LocalizedError {
    case noOutput
    /// Only between here and the second attempt with a new engine.
    case outputChanged
    case keepsStopping

    var errorDescription: String? {
        switch self {
        case .noOutput, .outputChanged: "There is no speaker or headphone to play on."
        case .keepsStopping: "The sound keeps being switched off."
        }
    }
}
