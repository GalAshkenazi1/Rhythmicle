import AVFAudio
import DrumAudio
import DrumCore
import Foundation

/// Holds the audio engine and the bridge it plays, and sees to it that they are stopped and freed safely. What should
/// happen when is up to `EngineController`.
///
/// There is always a bridge, which knows the song, the box and the mode. Unless something is playing it is parked, so
/// that this stays true without an engine.
@MainActor final class EngineHost {
    private(set) var bridge: RenderBridge
    /// Nil if the next one has to be made from scratch.
    private(set) var engine: AVAudioEngine?
    /// The output the latest engine was made for.
    private(set) var output: AudioOutput?
    /// The engine has been switched off, but can go on.
    private(set) var isIdle = false

    var onConfigurationChange: (() -> Void)?
    var onTick: (() -> Void)?

    private var observer: (any NSObjectProtocol)?
    /// Engines and bridges out of use. An audio callback that is just ending may still hold on to one; freed too early,
    /// the last reference to its songs and samples would go on the audio thread.
    private var replaced: [(engine: AVAudioEngine?, bridge: RenderBridge, at: ContinuousClock.Instant)] = []
    private var timer: Timer?

    init(bridge: RenderBridge) {
        bridge.park()
        self.bridge = bridge
    }

    var isRunning: Bool { engine?.isRunning == true }

    /// Starts an engine that plays this bridge, in place of what was here. If that fails, the old bridge stays.
    func open(_ engine: AVAudioEngine, _ new: RenderBridge, output: AudioOutput,
              willStart: ((AVAudioEngine) -> Void)?) throws {
        discardEngine()
        new.park()
        let node = new.makeSourceNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: new.format)
        // Before the start, because the output may change while the engine is starting. Sent on a thread of the engine's
        // own, which must not be kept waiting.
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.onConfigurationChange?() }
            }
        }
        willStart?(engine)
        startTimer()
        do {
            try engine.start()
        } catch {
            NotificationCenter.default.removeObserver(observer)
            engine.stop()
            replaced.append((engine, new, .now))
            throw error
        }
        replaced.append((nil, bridge, .now))
        bridge = new
        self.engine = engine
        self.output = output
        self.observer = observer
    }

    /// Silent at once, whatever was still ringing. The bridge stays, parked.
    func discardEngine() {
        if let observer = observer.take() { NotificationCenter.default.removeObserver(observer) }
        isIdle = false
        guard let engine = engine.take() else { return }
        // Parked first: that takes no longer than one block, stopping may. If the audio thread hangs it fails, but then
        // too the output is silent, and the next engine gets a bridge of its own.
        bridge.park()
        engine.stop()
        replaced.append((engine, bridge, .now))
        startTimer()
    }

    /// Keeps the engine for `wake`, unless its audio thread hangs: then that bridge would stay silent for good.
    func goIdle() {
        guard bridge.park() else { return discardEngine() }
        engine?.stop()
        isIdle = true
    }

    func wake() throws {
        try engine?.start()
        isIdle = false
        startTimer()
    }

    /// For when the controller is gone.
    func close() {
        discardEngine()
        // An audio callback may be ending now. This keeps everything until it has.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { withExtendedLifetime(self) {} }
    }

    // MARK: Timer

    /// In the common modes, so that it also fires while the user drags something.
    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        bridge.drainRetired()
        replaced.removeAll { $0.at.duration(to: .now) > .seconds(1) }
        onTick?()
        // Parked, the bridge needs no help.
        if engine == nil || isIdle, replaced.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }
}
