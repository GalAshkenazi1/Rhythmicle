import AVFAudio
import DrumAudio
import DrumCore
import Foundation
import Synchronization
import Testing
@testable import DrumCircle

/// Real engines on the simulator's output, with the system's events made up. What is heard is measured at the mixer, of
/// every engine the controller makes.
@MainActor @Suite(.serialized) struct EngineControllerTests {
    private final class FakeMonitor: AudioOutputMonitoring {
        var output = AudioOutput(devices: ["speaker"], sampleRate: 48_000)
        var latency = (output: 0.01, ioBuffer: 0.005)
        var onEvent: ((AudioEvent) -> Void)?
        /// How many of the next activations fail.
        var failures = 0
        private(set) var activations: [Bool] = []
        private(set) var isActive = false

        func deactivate() { isActive = false }

        func activate(mixWithOthers: Bool) throws {
            activations.append(mixWithOthers)
            guard failures == 0 else {
                failures -= 1
                throw NSError(domain: NSOSStatusErrorDomain, code: 561_017_449)
            }
            isActive = true
        }
    }

    private let monitor = FakeMonitor()
    private let recorder = Recorder()
    private let speaker = AudioOutput(devices: ["speaker"], sampleRate: 48_000)
    private let bluetooth = AudioOutput(devices: ["bluetooth"], sampleRate: 48_000)
    private let a = Box(name: "A", meter: Meter(4, 4), rings: [Self.fourKicks])
    private let b = Box(name: "B", meter: Meter(4, 4), rings: [Self.fourKicks])
    private static let fourKicks = Ring(voice: .kick, stepCount: 4, hits: (0..<4).map { Hit(step: $0) })

    private func song(bpm: Double = 240, countIn: Int = 0) -> Song {
        Song(name: "Test", bpm: bpm, boxes: [a, b], chain: [ChainEntry(boxID: a.id, repeats: 1)], countInBars: countIn)
    }

    /// Every hit is a block of `level`.
    nonisolated private static func kit(_ level: Float, seconds: Double = 0.01) -> EngineController.KitSource {
        { rate in
            let sample = SampleBuffer(frames: Array(repeating: level, count: Int(rate * seconds)), sampleRate: rate)
            let samples = Dictionary(uniqueKeysWithValues: VoiceRole.allCases.map { ($0, sample) })
            return ResolvedKit(Kit(id: "", name: "", samples: samples), fallback: nil, sampleRate: rate)
        }
    }

    private func controller(_ song: Song? = nil, kit: @escaping EngineController.KitSource = Self.kit(1),
                            idleDelay: Duration = .seconds(60)) -> EngineController {
        let engine = EngineController(song: song ?? self.song(), kit: kit, monitor: monitor, idleDelay: idleDelay)
        engine.willStart = { [recorder] in recorder.listen(to: $0.mainMixerNode) }
        return engine
    }

    private func wait(_ what: Comment, until condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record(what)
    }

    private func pause(_ milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    /// Plays until box B is the current one.
    private func playB(_ engine: EngineController) async {
        engine.play()
        await wait("A plays") { engine.currentPosition().isPlaying }
        engine.queue(boxID: b.id)
        await wait("B plays") { engine.currentPosition().isPlaying && engine.currentPosition().boxID == b.id }
    }

    /// Blocks that were on their way to the output already cannot be called back.
    private static let onItsWay = 0.06

    // MARK: Output lost

    /// The kick lasts 2 s, so letting it ring out would be heard.
    @Test func lostOutputIsSilentAtOnce() async {
        let engine = controller(song(bpm: 60), kit: Self.kit(1, seconds: 2))
        engine.play()
        await wait("sounds") { recorder.peak() > 0.2 }
        await pause(200)
        monitor.output = speaker
        monitor.onEvent?(.outputLost)
        let lost = Recorder.now
        await pause(800)
        #expect(recorder.peak(from: lost + Self.onItsWay) == 0)
        #expect(!engine.isPlaying && !engine.isRunning)
    }

    /// The news that the output was lost comes last. The beat must not be heard on the speaker meanwhile.
    @Test(arguments: [220, 1_000]) func lateLossIsNeverHeardOnTheNewOutput(lostAfter: Int) async {
        monitor.output = bluetooth
        let engine = controller()
        await playB(engine)
        await wait("sounds") { recorder.peak() > 0.2 }
        monitor.output = speaker
        monitor.onEvent?(.outputMayHaveChanged)
        let changed = Recorder.now
        await pause(140)
        monitor.onEvent?(.outputMayHaveChanged)
        await pause(lostAfter - 140)
        monitor.onEvent?(.outputLost)
        await pause(2_500)
        #expect(recorder.peak(from: changed + Self.onItsWay) == 0)
        #expect(!engine.isPlaying && !engine.isRunning)
    }

    @Test func nothingAfterALossBringsTheSoundBack() async {
        monitor.output = bluetooth
        let engine = controller()
        await playB(engine)
        await wait("sounds") { recorder.peak() > 0.2 }
        monitor.output = speaker
        monitor.onEvent?(.outputLost)
        let lost = Recorder.now
        monitor.onEvent?(.outputMayHaveChanged)
        monitor.onEvent?(.routeChanged(explained: monitor.output.devices))
        await pause(2_500)
        #expect(recorder.peak(from: lost + Self.onItsWay) == 0)
        #expect(!engine.isPlaying && !engine.isRunning)

        engine.play()
        await wait("plays again") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id)
        engine.stop()
    }

    /// The reason given for one new device says nothing about the next one.
    @Test func anExplanationCountsOnlyForItsDevice() async {
        monitor.output = bluetooth
        let engine = controller()
        await playB(engine)
        monitor.output.devices = ["usb"]
        monitor.onEvent?(.routeChanged(explained: monitor.output.devices))
        await pause(50)
        monitor.output = speaker
        monitor.onEvent?(.outputMayHaveChanged)
        let changed = Recorder.now
        await pause(1_000)
        monitor.onEvent?(.outputLost)
        await pause(500)
        #expect(recorder.peak(from: changed + Self.onItsWay) == 0)
        #expect(!engine.isPlaying)
    }

    /// Bluetooth, the speaker by choice, Bluetooth again, then it is lost: the choice is out of date by then.
    @Test func anExplanationEndsWhenTheDeviceChangesAgain() async {
        monitor.output = bluetooth
        let engine = controller()
        await playB(engine)
        monitor.output = speaker
        monitor.onEvent?(.routeChanged(explained: monitor.output.devices))
        await pause(50)
        monitor.output = bluetooth
        monitor.onEvent?(.outputMayHaveChanged)
        await pause(50)
        monitor.output = speaker
        monitor.onEvent?(.outputMayHaveChanged)
        let changed = Recorder.now
        await pause(1_000)
        monitor.onEvent?(.outputLost)
        await pause(500)
        #expect(recorder.peak(from: changed + Self.onItsWay) == 0)
        #expect(!engine.isPlaying)
    }

    /// The news of a USB device only gets through when the sound has already fallen back to the speaker.
    @Test func aLateExplanationDoesNotCountForTheSpeaker() async {
        monitor.output = bluetooth
        let engine = controller()
        await playB(engine)
        monitor.output = speaker
        monitor.onEvent?(.routeChanged(explained: ["usb"]))
        let changed = Recorder.now
        await pause(1_000)
        monitor.onEvent?(.outputLost)
        await pause(500)
        #expect(recorder.peak(from: changed + Self.onItsWay) == 0)
        #expect(!engine.isPlaying)
    }

    @Test func severalQuickChangesKeepPlaying() async {
        let engine = controller()
        await playB(engine)
        for device in ["bluetooth", "usb", "hdmi", "airplay"] {
            monitor.output.devices = [device]
            monitor.onEvent?(.routeChanged(explained: monitor.output.devices))
            await pause(900)
            #expect(engine.isPlaying && engine.isRunning && engine.problem == nil)
        }
        engine.stop()
    }

    // MARK: Other output changes

    /// Both the quick way, when the system says why the device changed, and the fallback when it never does.
    @Test(arguments: [true, false]) func newOutputGoesOnInTheSameBox(explained: Bool) async {
        let engine = controller(song(countIn: 1))
        await playB(engine)
        monitor.output = bluetooth
        monitor.latency.output = 0.2
        monitor.onEvent?(.outputMayHaveChanged)
        if explained { monitor.onEvent?(.routeChanged(explained: monitor.output.devices)) }
        let start = ContinuousClock.now
        await wait("rebuilt") { engine.latency.output == 0.2 }
        #expect(explained == (start.duration(to: .now) < .seconds(1)))
        await wait("goes on") { engine.currentPosition().isPlaying }
        #expect(engine.isPlaying && engine.currentPosition().boxID == b.id && !engine.currentPosition().isCountIn)
        engine.stop()
    }

    @Test func newSampleRateMakesTheKitAgainAndGoesOn() async {
        let rates = Rates()
        let engine = controller(kit: { rate in
            rates.add(rate)
            return Self.kit(1)(rate)
        })
        engine.sampleRate = { _ in 48_000 }
        await playB(engine)
        engine.sampleRate = { _ in 32_000 }
        monitor.output.sampleRate = 32_000
        monitor.onEvent?(.outputMayHaveChanged)
        let changed = Recorder.now
        await wait("made again") { rates.all.last == 32_000 }
        await wait("goes on") { recorder.peak(from: changed + 0.3) > 0.2 }
        #expect(engine.currentPosition().isPlaying && engine.currentPosition().boxID == b.id)
        engine.stop()
    }

    @Test func notificationWithoutAChangeLeavesTheEngineAlone() async {
        let engine = controller()
        await playB(engine)
        let before = engine.engineInUse
        monitor.onEvent?(.outputMayHaveChanged)
        monitor.onEvent?(.routeChanged(explained: nil))
        await pause(600)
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

    /// With Bluetooth the system only knows the latency a while after the start.
    @Test func latencyIsReadAgain() async {
        let engine = controller()
        engine.play()
        #expect(engine.latency.output == 0.01)
        monitor.latency.output = 0.25
        await wait("new latency") { engine.latency.output == 0.25 }
        engine.stop()
    }

    // MARK: Interruptions

    @Test(arguments: [true, false]) func interruption(shouldResume: Bool) async {
        let engine = controller()
        await playB(engine)
        monitor.onEvent?(.interruptionBegan(outputLost: false))
        #expect(!engine.isPlaying && !engine.isRunning && !engine.currentPosition().isPlaying)
        monitor.onEvent?(.interruptionEnded(shouldResume: shouldResume, stayedInFront: true))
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
        monitor.onEvent?(.interruptionEnded(shouldResume: true, stayedInFront: true))
        #expect(!engine.isPlaying)
    }

    @Test func outputLostDuringAnInterruptionKeepsItStopped() async {
        let engine = controller()
        await playB(engine)
        monitor.onEvent?(.interruptionBegan(outputLost: false))
        monitor.onEvent?(.outputLost)
        monitor.onEvent?(.interruptionEnded(shouldResume: true, stayedInFront: true))
        #expect(!engine.isPlaying)
    }

    // MARK: Idle

    @Test func goesIdleOnlyOnceSilentAndPlaysAgainAtOnce() async {
        let engine = controller(kit: Self.kit(1, seconds: 1.5), idleDelay: .milliseconds(200))
        await playB(engine)
        let before = engine.engineInUse
        engine.stop()
        let stopped = ContinuousClock.now
        #expect(monitor.isActive)
        await wait("idle") { !engine.isRunning }
        #expect(stopped.duration(to: .now) > .seconds(1))   // the last kick rang out first
        #expect(!monitor.isActive)                          // other apps may go on

        let restarted = Recorder.now
        engine.play()
        #expect(engine.isRunning && engine.engineInUse === before && monitor.isActive)
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id)
        await wait("sounds") { recorder.peak(from: restarted) > 0.2 }
        engine.stop()
    }

    @Test func playingNeverGoesIdle() async {
        let engine = controller(idleDelay: .milliseconds(100))
        engine.play()
        await pause(800)
        #expect(engine.isRunning && engine.currentPosition().isPlaying)
        engine.stop()
    }

    /// With and without a change of output meanwhile, which throws the idle engine away.
    @Test(arguments: [false, true]) func editsWhileIdleTakeEffect(outputChanges: Bool) async {
        let engine = controller(idleDelay: .milliseconds(100))
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        let before = engine.engineInUse
        engine.stop()
        await wait("idle") { !engine.isRunning }

        if outputChanges {
            monitor.output = bluetooth
            monitor.onEvent?(.routeChanged(explained: monitor.output.devices))
            await pause(400)
            #expect(!engine.isRunning)
        }
        engine.setMode(.chain)
        #expect(engine.currentPosition().mode == .chain)
        engine.setMode(.jam)
        engine.select(boxID: b.id)
        #expect(engine.currentPosition().boxID == b.id)
        for number in 1...500 {
            var edited = song()
            edited.name = "\(number)"
            edited.boxes[1].bpmOverride = number == 500 ? 200 : 60
            engine.apply(song: edited)
        }
        engine.apply(kit: Self.kit(0.5))
        await pause(300)

        let restarted = Recorder.now
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id && engine.currentPosition().bpm == 200)
        #expect((engine.engineInUse === before) == !outputChanges)
        await pause(700)
        let peak = recorder.peak(from: restarted)
        #expect(peak > 0.2 && peak < 0.3)
        engine.stop()
    }

    // MARK: The system stops the engine

    /// The notification comes while the engine is starting, before anyone could have seen it running.
    @Test func changeDuringTheStartIsNotMissed() async {
        let engine = controller()
        var engines = 0
        engine.willStart = { [recorder, monitor] new in
            recorder.listen(to: new.mainMixerNode)
            engines += 1
            guard engines == 1 else { return }
            monitor.output.sampleRate = 44_100
            NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: new)
        }
        engine.play()
        await wait("made again") { engines == 2 }
        await wait("plays") { engine.currentPosition().isPlaying }
        engine.stop()
    }

    @Test(arguments: [true, false]) func engineStoppedByTheSystemGoesOn(withNotification: Bool) async {
        let engine = controller()
        var engines = 0
        engine.willStart = { [recorder] new in
            recorder.listen(to: new.mainMixerNode)
            engines += 1
            if engines == 1, withNotification {
                NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: new)
            }
        }
        engine.play()
        engine.engineInUse?.stop()
        let stopped = Recorder.now
        await wait("sounds again") { recorder.peak(from: stopped + 0.1) > 0.2 }
        #expect(engine.isPlaying && engine.problem == nil)
        engine.stop()
    }

    @Test func engineThatKeepsStoppingIsGivenUp() async {
        let engine = controller()
        var engines = 0
        engine.willStart = { new in
            engines += 1
            DispatchQueue.main.async { new.stop() }
        }
        engine.play()
        await wait("problem") { engine.problem != nil }
        #expect(!engine.isPlaying && !engine.isRunning)
        #expect(engines == 3)   // the first one and two more tries
        await pause(600)
        #expect(engines == 3)
    }

    // MARK: A box chosen while stopped

    @Test(arguments: [AudioEvent.outputLost, .interruptionBegan(outputLost: false), .servicesReset])
    func chosenBoxSurvives(_ event: AudioEvent) async {
        let engine = controller()
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        engine.stop()
        await wait("stopped") { engine.currentPosition().boxID == a.id }
        engine.select(boxID: b.id)
        monitor.onEvent?(event)
        #expect(engine.currentPosition().boxID == b.id)
        engine.play()
        await wait("plays again") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id)
        engine.stop()
    }

    @Test func chosenBoxSurvivesAFailedPlay() async {
        let engine = controller()
        engine.select(boxID: b.id)
        monitor.failures = 1
        engine.play()
        #expect(engine.problem?.hasPrefix("Rhythmicle couldn't start the sound.") == true)
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id)
        engine.stop()
    }

    @Test(arguments: [PlayMode.jam, .chain]) func selectingTwiceKeepsTheBoxAndTheMode(mode: PlayMode) async {
        var both = song()
        both.chain.append(ChainEntry(boxID: b.id, repeats: 1))
        let engine = controller(both)
        engine.setMode(mode)
        engine.select(boxID: b.id)
        engine.select(boxID: b.id)
        #expect(engine.currentPosition().boxID == b.id && engine.currentPosition().mode == mode)
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id && engine.currentPosition().mode == mode)
        engine.stop()
    }

    /// The first play is called off while the kit is still being made.
    @Test(arguments: [PlayMode.jam, .chain]) func selectionSurvivesAStopBeforeTheFirstBeat(mode: PlayMode) async {
        var both = song()
        both.chain.append(ChainEntry(boxID: b.id, repeats: 1))
        let engine = controller(both, kit: { rate in
            Thread.sleep(forTimeInterval: 0.5)
            return Self.kit(1)(rate)
        })
        engine.setMode(mode)
        engine.select(boxID: b.id)
        engine.play()
        #expect(!engine.currentPosition().isPlaying)
        engine.stop()
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id)
        engine.stop()
    }

    /// Opening a song selects its first box, which need not be the first of its chain.
    @Test func choosingChainModeStartsAtTheTopOfTheChain() async throws {
        let engine = controller(backwards)
        let store = try SongStore(directory: .temporaryDirectory.appending(path: UUID().uuidString))
        let model = AppModel(store: store, engine: engine, presets: [], song: backwards)
        model.setPlayMode(.chain)
        model.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id && engine.currentPosition().mode == .chain)
        model.stop()

        // A box tapped after that counts.
        model.tapBox(a.id)
        await wait("A is selected") { engine.currentPosition().boxID == a.id }
        model.play()
        await wait("plays again") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == a.id && engine.currentPosition().mode == .chain)
        model.stop()
    }

    /// The same while the first beat still waits for the kit.
    @Test func choosingChainModeBeforeTheFirstBeatStartsAtTheTop() async {
        let engine = controller(backwards, kit: { rate in
            Thread.sleep(forTimeInterval: 0.5)
            return Self.kit(1)(rate)
        })
        engine.select(boxID: a.id)
        engine.play()
        engine.setMode(.chain)
        #expect(!engine.currentPosition().isPlaying)
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id)
        engine.stop()
    }

    /// The same in the second or so after an output change. Playback goes on there without a count-in, as after any change.
    @Test func choosingChainModeAfterAnOutputChangeStartsAtTheTop() async {
        var song = backwards
        song.countInBars = 1
        let engine = controller(song)
        engine.select(boxID: a.id)
        engine.play()
        await wait("A plays") { engine.currentPosition().isPlaying && !engine.currentPosition().isCountIn }
        monitor.output = bluetooth
        monitor.onEvent?(.outputMayHaveChanged)
        #expect(engine.isPlaying && !engine.currentPosition().isPlaying, "It waits for more news")
        engine.setMode(.chain)
        await wait("goes on") { engine.currentPosition().isPlaying }
        let position = engine.currentPosition()
        #expect(position.boxID == b.id && position.mode == .chain && !position.isCountIn)
        engine.stop()
    }

    /// Boxes A and B, but its chain begins with B.
    private var backwards: Song {
        var song = song()
        song.chain = [b, a].map { ChainEntry(boxID: $0.id, repeats: 1) }
        return song
    }

    /// The model does not ask the engine, so both must come to the same mode.
    @Test func modelAndEngineAgreeOnTheMode() async throws {
        let engine = controller(backwards)
        let store = try SongStore(directory: .temporaryDirectory.appending(path: UUID().uuidString))
        let model = AppModel(store: store, engine: engine, presets: [], song: backwards)
        func agree(_ mode: PlayMode, _ when: Comment) async {
            #expect(model.playMode == mode, when)
            await wait(when) { engine.currentPosition().mode == mode }
        }
        await agree(.jam, "after opening a song")
        model.setPlayMode(.chain)
        await agree(.chain, "chosen")
        model.tapBox(a.id)
        model.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        await agree(.chain, "playing")
        monitor.output = bluetooth
        monitor.onEvent?(.routeChanged(explained: monitor.output.devices))
        await wait("goes on") { engine.currentPosition().isPlaying }
        await agree(.chain, "after an output change")
        model.tapBox(a.id)
        await agree(.jam, "after queueing")
        model.setPlayMode(.chain)
        model.stop()
        await agree(.chain, "after a stop")
    }

    /// Queueing toggles and leaves chain mode; neither may happen to somebody who only looks for a box to start with.
    @Test func queueingWhileStoppedSelects() {
        let engine = controller()
        engine.setMode(.chain)
        engine.queue(boxID: b.id)
        engine.queue(boxID: b.id)
        let position = engine.currentPosition()
        #expect(position.boxID == b.id && position.mode == .chain && position.queuedBoxID == nil)
    }

    @Test func deletedSelectionDoesNotStopPlay() async {
        let engine = controller()
        engine.select(boxID: b.id)
        var edited = song()
        edited.boxes.removeLast()
        engine.apply(song: edited)
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == a.id)
        engine.stop()
    }

    // MARK: MIDI

    /// The MIDI side has to be told of each new bridge, with the latency that goes with it.
    @Test func hitsOfEveryBridgeReachMIDI() async {
        let engine = controller()
        var bridges: [RenderBridge] = [], latencies: [Double] = []
        engine.onBridgeChange = {
            bridges.append($0)
            latencies.append(engine.latency.output)
        }
        #expect(bridges.count == 1)     // the present one, at once
        await playB(engine)
        monitor.latency.output = 0.3
        monitor.onEvent?(.servicesReset)
        #expect(bridges.count == 3 && latencies.last == 0.3)
        await wait("hits") { (bridges.last?.midiEvents.pop()?.event.voice) == .kick }
        engine.stop()
    }

    // MARK: Problems

    @Test func failureIsShownAndCanBeRetried() async {
        let engine = controller()
        monitor.failures = 1
        engine.play()
        #expect(!engine.isPlaying && !engine.isRunning)
        #expect(engine.problem?.contains("couldn't start the sound") == true)
        engine.play()
        #expect(engine.problem == nil)
        await wait("plays") { engine.currentPosition().isPlaying }
        engine.stop()
    }

    @Test func oneFailedRebuildIsRetriedQuietly() async {
        let engine = controller()
        await playB(engine)
        monitor.failures = 1
        monitor.onEvent?(.servicesReset)
        #expect(engine.isPlaying && engine.problem == nil)
        await wait("goes on") { engine.isRunning && engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id && engine.problem == nil)
        engine.stop()
    }

    @Test func rebuildThatKeepsFailingIsShownAndKeepsTheBox() async {
        let engine = controller()
        await playB(engine)
        monitor.failures = 2
        monitor.onEvent?(.servicesReset)
        await wait("problem") { engine.problem != nil }
        #expect(!engine.isPlaying && !engine.isRunning)
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        #expect(engine.currentPosition().boxID == b.id && engine.problem == nil)
        engine.stop()
    }

    // MARK: Engine

    @Test func startingTwiceKeepsTheEngine() throws {
        let engine = controller()
        try engine.start()
        let first = engine.engineInUse
        try engine.start()
        #expect(first != nil && engine.engineInUse === first)
        #expect(monitor.activations.count == 1)
        #expect(!engine.isPlaying)
    }

    @Test func mixingCanBeChangedWhilePlaying() async {
        let engine = controller()
        await playB(engine)
        let before = engine.engineInUse
        engine.mixWithOthers = true
        engine.mixWithOthers = true
        #expect(monitor.activations == [false, true])
        #expect(engine.isPlaying && engine.engineInUse === before)
        engine.stop()
    }

    @Test func droppedControllerFallsSilent() async throws {
        var engine: EngineController? = controller(song(bpm: 60), kit: Self.kit(1, seconds: 2))
        engine?.play()
        await wait("sounds") { recorder.peak() > 0.2 }
        let audio = try #require(engine?.engineInUse)
        weak let dropped = engine
        engine = nil
        #expect(dropped == nil)
        await wait("stopped") { !audio.isRunning }
        let stopped = Recorder.now
        await pause(500)
        #expect(recorder.peak(from: stopped + Self.onItsWay) == 0)
    }

    // MARK: Kits

    @Test func slowKitsDoNotBlockAndTheLatestWins() async {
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
        await pause(2_500)
        #expect(abs(recorder.peak(from: Recorder.now - 0.8) - 0.25) < 0.001)
        engine.stop()
    }

    /// Pressing play just after launch must not make the same kit again.
    @Test func playDoesNotRestartAKitOnItsWay() async {
        let rates = Rates()
        let engine = controller(kit: { rate in
            rates.add(rate)
            Thread.sleep(forTimeInterval: 0.3)
            return Self.kit(1)(rate)
        })
        engine.sampleRate = { _ in 48_000 }
        await pause(50)
        engine.play()
        await wait("plays") { engine.currentPosition().isPlaying }
        await pause(500)
        #expect(rates.all == [48_000])
        engine.stop()
    }

    // MARK: Sound

    /// What really leaves the engine: the full level on each channel, and a hit every half second, to the frame. The
    /// session gives another sample rate than the engine here, at least in the simulator; if the controller believed it,
    /// resampling would raise the peak.
    @Test func soundLeavesTheEngineOnTime() async {
        let engine = controller(song(bpm: 120))
        engine.play()
        await pause(3_000)
        engine.stop()
        let sound = recorder.sound
        let samples = sound.chunks.flatMap(\.samples)
        #expect(abs(recorder.peak() - 0.5) < 0.001)
        let onsets = samples.indices.dropFirst().filter { samples[$0] > 0.2 && samples[$0 - 1] <= 0.2 }
        let gaps = zip(onsets, onsets.dropFirst()).map { $1 - $0 }
        print("soundLeavesTheEngineOnTime: peak \(recorder.peak()), rate \(sound.sampleRate), gaps \(gaps)")
        #expect(gaps.count >= 3)
        for gap in gaps { #expect(abs(Double(gap) - sound.sampleRate / 2) <= 2) }
    }
}

private final class Rates: Sendable {
    private let state = Mutex<[Double]>([])
    var all: [Double] { state.withLock { $0 } }
    func add(_ rate: Double) { state.withLock { $0.append(rate) } }
}

/// Collects the first channel of every mixer it listens to, with the time each piece is heard.
private final class Recorder: Sendable {
    struct Chunk: Sendable {
        var start: Double
        var samples: [Float]
    }

    struct Sound: Sendable {
        var chunks: [Chunk] = []
        var sampleRate = 44_100.0
    }

    private let state = Mutex(Sound())
    var sound: Sound { state.withLock { $0 } }

    static var now: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    func peak(from start: Double = 0) -> Float {
        let sound = sound
        var peak: Float = 0
        for chunk in sound.chunks {
            let skipped = max(Int((start - chunk.start) * sound.sampleRate), 0)
            for sample in chunk.samples.dropFirst(skipped) { peak = max(peak, abs(sample)) }
        }
        return peak
    }

    /// The tap is called on a thread of the engine's.
    func listen(to node: AVAudioNode) {
        node.installTap(onBus: 0, bufferSize: 4_096, format: nil) { [self] buffer, time in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            let chunk = Chunk(start: AVAudioTime.seconds(forHostTime: time.hostTime), samples: samples)
            let sampleRate = buffer.format.sampleRate
            state.withLock {
                $0.chunks.append(chunk)
                $0.sampleRate = sampleRate
            }
        }
    }
}
