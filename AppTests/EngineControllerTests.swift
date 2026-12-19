import AVFAudio
import DrumAudio
import DrumCore
import Foundation
import Synchronization
import Testing
@testable import DrumCircle

/// Real engines on the simulator's output, with the system's events made up.
@MainActor @Suite(.serialized) struct EngineControllerTests {
    private final class FakeMonitor: AudioOutputMonitoring {
        var output = AudioOutput(devices: ["speaker"], sampleRate: 48_000)
        var latency = (output: 0.01, ioBuffer: 0.005)
        var onEvent: ((AudioEvent) -> Void)?
        var error: (any Error)?

        func activate(mixWithOthers: Bool) throws {
            if let error { throw error }
        }
    }

    private let monitor = FakeMonitor()
    private let a = Box(name: "A", meter: Meter(4, 4), rings: [Self.fourKicks])
    private let b = Box(name: "B", meter: Meter(4, 4), rings: [Self.fourKicks])
    private static let fourKicks = Ring(voice: .kick, stepCount: 4, hits: (0..<4).map { Hit(step: $0) })

    private func song(bpm: Double = 240, countIn: Int = 0) -> Song {
        Song(name: "Test", bpm: bpm, boxes: [a, b], chain: [ChainEntry(boxID: a.id, repeats: 1)], countInBars: countIn)
    }

    /// Every hit is a block of `level` that lasts 10 ms.
    nonisolated private static func kit(_ level: Float) -> EngineController.KitSource {
        { rate in
            let sample = SampleBuffer(frames: Array(repeating: level, count: Int(rate / 100)), sampleRate: rate)
            let samples = Dictionary(uniqueKeysWithValues: VoiceRole.allCases.map { ($0, sample) })
            return ResolvedKit(Kit(id: "", name: "", samples: samples), fallback: nil, sampleRate: rate)
        }
    }

    private func controller(_ song: Song? = nil) -> EngineController {
        EngineController(song: song ?? self.song(), kit: Self.kit(1), monitor: monitor)
    }

    private func wait(_ what: Comment, until condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record(what)
    }

    /// Plays until box B is the current one.
    private func playB(_ engine: EngineController) async {
        engine.play()
        engine.queue(boxID: b.id)
        await wait("B plays") { engine.currentPosition().isPlaying && engine.currentPosition().boxID == b.id }
    }

    // MARK: Output changes

    @Test func lostOutputStopsPlayback() async throws {
        let engine = controller(song(countIn: 1))
        await playB(engine)

        monitor.output = AudioOutput(devices: ["bluetooth"], sampleRate: 44_100)
        monitor.latency.output = 0.2
        monitor.onEvent?(.outputMayHaveChanged)
        await wait("rebuilt") { engine.latency.output == 0.2 }
        #expect(engine.isRunning && engine.isPlaying)
        await wait("goes on") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id && !engine.currentPosition().isCountIn)

        monitor.output = AudioOutput(devices: ["speaker"], sampleRate: 48_000)
        monitor.onEvent?(.outputMayHaveChanged)     // the order they really come in varies
        monitor.onEvent?(.outputLost)
        #expect(!engine.isPlaying)
        try await Task.sleep(for: .milliseconds(500))
        #expect(!engine.isPlaying && !engine.currentPosition().isPlaying)

        engine.play()
        await wait("plays again") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id && engine.currentPosition().isCountIn)
        engine.stop()
    }

    @Test func notificationWithoutAChangeLeavesTheEngineAlone() async throws {
        let engine = controller()
        await playB(engine)
        let before = engine.engineInUse
        monitor.onEvent?(.outputMayHaveChanged)
        try await Task.sleep(for: .milliseconds(400))
        #expect(before != nil && engine.engineInUse === before)
        #expect(engine.currentPosition().isPlaying)
        engine.stop()
    }

    @Test func servicesResetMakesANewEngineAndGoesOn() async {
        let engine = controller()
        await playB(engine)
        let before = engine.engineInUse
        monitor.onEvent?(.servicesReset)
        #expect(engine.isRunning && engine.engineInUse !== before)
        await wait("goes on") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id)
        engine.stop()
    }

    // MARK: Interruptions

    @Test(arguments: [true, false]) func interruption(shouldResume: Bool) async {
        let engine = controller()
        await playB(engine)
        monitor.onEvent?(.interruptionBegan(outputLost: false))
        #expect(!engine.isPlaying && !engine.isRunning && !engine.currentPosition().isPlaying)
        monitor.onEvent?(.interruptionEnded(shouldResume: shouldResume))
        #expect(engine.isPlaying == shouldResume)
        if shouldResume {
            await wait("plays again") { engine.currentPosition().isPlaying }
            #expect(engine.currentPosition().boxID == b.id)
        }
        engine.stop()
    }

    @Test func stoppedPlaybackStaysStoppedAfterAnInterruption() {
        let engine = controller()
        engine.play()
        engine.stop()
        monitor.onEvent?(.interruptionBegan(outputLost: false))
        monitor.onEvent?(.interruptionEnded(shouldResume: true))
        #expect(!engine.isPlaying)
    }

    @Test func outputLostDuringAnInterruptionKeepsItStopped() async {
        let engine = controller()
        await playB(engine)
        monitor.onEvent?(.interruptionBegan(outputLost: false))
        monitor.onEvent?(.outputLost)
        monitor.onEvent?(.interruptionEnded(shouldResume: true))
        #expect(!engine.isPlaying)
    }

    // MARK: Problems

    @Test func failureIsShownAndCanBeRetried() async {
        let engine = controller()
        monitor.error = NSError(domain: NSOSStatusErrorDomain, code: 561_017_449)
        engine.play()
        #expect(!engine.isPlaying && !engine.isRunning)
        #expect(engine.problem?.contains("couldn't start the sound") == true)
        monitor.error = nil
        engine.play()
        #expect(engine.problem == nil)
        await wait("plays") { engine.currentPosition().isPlaying }
        engine.stop()
    }

    // MARK: Kits

    @Test func slowKitsDoNotBlockAndTheLatestWins() async throws {
        let engine = controller()
        for number in 1...5 {
            engine.apply { rate in
                #expect(!Thread.isMainThread)
                Thread.sleep(forTimeInterval: 0.3)
                return Self.kit(number == 5 ? 0.5 : 0.1)(rate)
            }
        }
        let start = ContinuousClock.now
        engine.play()
        #expect(start.duration(to: .now) < .seconds(1))
        let sound = try await recording(of: engine, seconds: 2.5)
        #expect(abs((sound.samples.suffix(Int(sound.sampleRate / 2)).max() ?? 0) - 0.25 * Self.mixerGain) < 0.001)
        engine.stop()
    }

    // MARK: Sound

    /// What really leaves the engine: the right level, and a hit every half second, to the frame. The session gives
    /// another sample rate than the engine here, at least in the simulator; if the controller believed it, resampling
    /// would raise the peak.
    @Test func soundLeavesTheEngineOnTime() async throws {
        let engine = controller(song(bpm: 120))
        engine.play()
        let sound = try await recording(of: engine, seconds: 3)
        engine.stop()
        #expect(abs((sound.samples.max() ?? 0) - 0.5 * Self.mixerGain) < 0.001)
        let onsets = sound.samples.indices.dropFirst().filter {
            sound.samples[$0] > 0.2 && sound.samples[$0 - 1] <= 0.2
        }
        let gaps = zip(onsets, onsets.dropFirst()).map { $1 - $0 }
        print("soundLeavesTheEngineOnTime: peak \(sound.samples.max() ?? 0), rate \(sound.sampleRate), gaps \(gaps)")
        #expect(gaps.count >= 3)
        for gap in gaps { #expect(abs(Double(gap) - sound.sampleRate / 2) <= 2) }
    }

    /// Apple's mixer places a mono source in the middle of two channels, each 3 dB quieter.
    private static let mixerGain = Float(0.5).squareRoot()

    private func recording(of engine: EngineController, seconds: Double) async throws -> Recorder.Sound {
        let mixer = try #require(engine.engineInUse).mainMixerNode
        let recorder = Recorder()
        recorder.listen(to: mixer)
        try await Task.sleep(for: .seconds(seconds))
        mixer.removeTap(onBus: 0)
        return recorder.sound
    }
}

/// Collects the first channel of a node's output.
private final class Recorder: Sendable {
    struct Sound: Sendable {
        var samples: [Float] = []
        var sampleRate = 0.0
    }

    private let state = Mutex(Sound())
    var sound: Sound { state.withLock { $0 } }

    /// The tap is called on a thread of the engine's.
    func listen(to node: AVAudioNode) {
        node.installTap(onBus: 0, bufferSize: 4_096, format: nil) { [self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            let sampleRate = buffer.format.sampleRate
            state.withLock {
                $0.samples += samples
                $0.sampleRate = sampleRate
            }
        }
    }
}
