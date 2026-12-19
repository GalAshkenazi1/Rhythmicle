import CoreGraphics
import DrumCore
import Foundation
import Testing
@testable import DrumCircle

@MainActor @Suite struct AppModelTests {
    private let engine = FakeEngine()
    private let layout = CircleLayout(size: CGSize(width: 600, height: 600), ringCount: 3)

    private func model(_ song: Song? = nil) throws -> AppModel {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        return AppModel(store: try SongStore(directory: directory), engine: engine, presets: try PresetLibrary.load(),
                        song: song ?? .blank(name: "Test"))
    }

    /// Boxes A, B and C, in Jam mode.
    private func modelWithThreeBoxes() throws -> AppModel {
        var song = Song.blank(name: "Test")
        song.addBox(duplicating: nil)
        song.addBox(duplicating: nil)
        return try model(song)
    }

    // MARK: Song

    @Test func startsWithTheRockPreset() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let model = AppModel(store: try SongStore(directory: directory), engine: engine,
                             presets: try PresetLibrary.load())
        #expect(model.song.name == "Rock")
        #expect(model.genre == "rock")
        #expect(engine.songs.last == model.song)
    }

    @Test func editTogglesAndReachesEngine() throws {
        let model = try model(), box = model.selectedBoxID
        model.edit { $0.toggleHit(boxID: box, ring: 1, step: 4) }
        #expect(model.song.boxes[0].rings[1].hit(at: 4) != nil)
        #expect(engine.songs.last == model.song)
    }

    @Test func editsWhilePlayingReachTheEngine() throws {
        let model = try model()
        model.play()
        let sent = engine.songs.count
        model.tapCircle(at: layout.point(ring: 0, position: 8, stepCount: 16), layout: layout)
        #expect(engine.songs.count == sent + 1)
        #expect(engine.songs.last?.boxes[0].rings[0].hit(at: 8) != nil)
        #expect(engine.isPlaying)
    }

    @Test func anEditThatChangesNothingIsNotSent() throws {
        let model = try model(), sent = engine.songs.count
        model.edit { $0.setBPM($0.bpm) }
        #expect(engine.songs.count == sent)
    }

    @Test func loadStopsPlayback() throws {
        let model = try modelWithThreeBoxes()
        model.tapBox(model.song.boxes[1].id)
        model.play()
        engine.calls = []
        let song = Song.blank(name: "Other")
        model.load(song)
        #expect(!engine.isPlaying)
        #expect(engine.calls == [.stop, .apply, .setMode(.jam), .select(song.boxes[0].id)])
        #expect(model.song == song && model.selectedBoxID == song.boxes[0].id)
    }

    // MARK: Boxes and playback

    @Test func tapBoxWhileStoppedSelects() throws {
        let model = try modelWithThreeBoxes(), b = model.song.boxes[1].id
        engine.calls = []
        model.tapBox(b)
        #expect(model.selectedBoxID == b)
        #expect(engine.calls == [.select(b)])
    }

    @Test func tapBoxWhilePlayingShowsAndQueues() throws {
        let model = try modelWithThreeBoxes(), b = model.song.boxes[1].id
        model.play()
        engine.calls = []
        model.tapBox(b)
        #expect(model.selectedBoxID == b)
        #expect(engine.calls == [.queue(b)])
    }

    @Test func playStartsTheBoxOnScreen() throws {
        let model = try modelWithThreeBoxes(), a = model.song.boxes[0].id, b = model.song.boxes[1].id
        model.play()
        model.tapBox(b)
        model.stop()
        model.selectedBoxID = a
        engine.calls = []
        model.play()
        #expect(engine.calls == [.select(a), .play])

        model.stop()
        engine.mode = .chain
        engine.calls = []
        model.play()
        #expect(engine.calls == [.play])
    }

    @Test func nothingIsHeardWhileStopped() throws {
        let model = try model()
        #expect(model.playback.heard == nil)
        model.play()
        #expect(model.playback.heard?.boxID == model.selectedBoxID)
        model.stop()
        #expect(model.playback.heard == nil)
    }

    @Test func captionSaysWhyNothingIsHeardYet() throws {
        let model = try model()
        #expect(model.playbackCaption == "BPM")
        engine.isReady = false
        model.play()
        #expect(model.playbackCaption == "Getting ready")
        engine.isReady = true
        engine.isCountingIn = true
        #expect(model.playbackCaption == "Count-in")
        engine.isCountingIn = false
        #expect(model.playbackCaption == "BPM")
        engine.isReady = false
        model.stop()
        #expect(model.playbackCaption == "BPM")
    }

    @Test func aProblemIsShownUntilPlayWorks() throws {
        let model = try model()
        #expect(model.problem == nil)
        engine.nextProblem = "No sound"
        model.play()
        #expect(model.problem == "No sound" && !model.isPlaying)
        #expect(model.playbackCaption == "BPM", "It is not getting ready")
        model.play()
        #expect(model.problem == nil && model.isPlaying)
    }

    @Test func latencyDelaysWhatIsHeard() throws {
        let model = try model()
        model.play()
        engine.startedAt -= 1
        let early = try #require(model.playback.heard)
        engine.latency = (0.3, 0.1)
        let late = try #require(model.playback.heard)
        #expect(abs(early.beatInBar - late.beatInBar - 0.4 * model.song.bpm / 60) < 0.05)
    }

    @Test func deletingTheBoxOnScreenShowsANeighbour() throws {
        let model = try modelWithThreeBoxes(), b = model.song.boxes[1].id, c = model.song.boxes[2].id
        model.play()
        model.tapBox(b)
        model.edit { $0.deleteBox(b) }
        #expect(model.selectedBoxID == c && model.box.id == c)
        model.edit { $0.deleteBox(c) }
        #expect(model.box.id == model.song.boxes[0].id)
    }

    @Test func aDeletedBoxThatIsStillHeardIsNotShown() throws {
        let model = try modelWithThreeBoxes(), a = model.song.boxes[0].id, b = model.song.boxes[1].id
        model.play()
        model.edit { $0.deleteBox(a) }
        #expect(model.playback.heard?.boxID == a)
        #expect(model.song.boxes.allSatisfy { model.playback.state(of: $0.id, shown: b) == .plain })
        #expect(model.box.flashes(at: try #require(model.playback.heard), loops: true).isEmpty)
    }

    @Test func stripShowsWhatIsHeardAndWhatIsNext() {
        let a = UUID(), b = UUID(), c = UUID()
        func playback(rendered: UUID, heard: UUID?, queued: UUID?, mode: PlayMode = .jam) -> Playback {
            var position = PlaybackPosition.stopped
            (position.isPlaying, position.boxID, position.queuedBoxID, position.mode) = (true, rendered, queued, mode)
            return Playback(position: position, heard: heard.map {
                HeardPosition(boxID: $0, beatInBar: 0, barLength: 4, barStartBeat: 0, bpm: 100, isCountIn: false)
            })
        }
        let queued = playback(rendered: a, heard: a, queued: b)
        #expect([a, b, c].map { queued.state(of: $0, shown: b) } == [.current, .next, .plain])
        // B is on its way to the ear: still next, not for a moment nothing.
        let switching = playback(rendered: b, heard: a, queued: nil)
        #expect([a, b, c].map { switching.state(of: $0, shown: b) } == [.current, .next, .plain])
        // The playing box, queued again, simply plays on.
        #expect(playback(rendered: a, heard: a, queued: a).state(of: a, shown: a) == .current)
        #expect(playback(rendered: b, heard: a, queued: nil, mode: .chain).state(of: b, shown: a) == .plain)
        let stopped = Playback(position: .stopped, heard: nil)
        #expect([a, b, c].map { stopped.state(of: $0, shown: b) } == [.plain, .current, .plain])
    }

    // MARK: Circle

    @Test func aTapOnARingSelectsIt() throws {
        let model = try model()
        model.tapCircle(at: layout.point(ring: 2, position: 5, stepCount: 16), layout: layout)
        #expect(model.box.rings[2].hits.map(\.step) == [5])
        #expect(model.selectedRingIndex == 2 && model.cursorStep == 5)
        model.tapCircle(at: layout.point(ring: 2, position: 5, stepCount: 16), layout: layout)
        #expect(model.box.rings[2].hits.isEmpty)
    }

    @Test func aTapOutsideTogglesOnTheSelectedRing() throws {
        let model = try model()
        model.selectedRingIndex = 1
        model.tapCircle(at: CGPoint(x: 595, y: 300), layout: layout)
        #expect(model.box.rings.map { $0.hits.map(\.step) } == [[], [4], []])
        #expect(model.selectedRingIndex == 1)
    }

    @Test func velocityDragNeedsTheModeAndAHit() throws {
        let model = try model(), point = layout.point(ring: 0, position: 4, stepCount: 16)
        model.tapCircle(at: point, layout: layout)
        #expect(model.velocityDrag(from: point, layout: layout) == nil)
        model.velocityMode = true
        #expect(model.velocityDrag(from: layout.point(ring: 0, position: 5, stepCount: 16), layout: layout) == nil)
        #expect(model.velocityDrag(from: CGPoint(x: 595, y: 300), layout: layout) == nil, "Not from outside the ring")

        let drag = try #require(model.velocityDrag(from: point, layout: layout))
        model.drag(drag, verticalTravel: 100)
        #expect(abs((model.box.rings[0].hit(at: 4)?.velocity ?? 0) - 0.5) < 1e-9)
        model.drag(drag, verticalTravel: 1_000)
        #expect(model.box.rings[0].hit(at: 4)?.velocity == 0.05)
        model.drag(drag, verticalTravel: -1_000)
        #expect(model.box.rings[0].hit(at: 4)?.velocity == 1)
        #expect(model.box.rings[0].hits.count == 1)
    }

    /// A drag belongs to the hit it began on, even if the user sees another box by then.
    @Test func velocityDragStaysWithItsHit() throws {
        let model = try modelWithThreeBoxes(), point = layout.point(ring: 0, position: 4, stepCount: 16)
        for box in model.song.boxes { model.edit { $0.toggleHit(boxID: box.id, ring: 0, step: 4) } }
        model.velocityMode = true
        let drag = try #require(model.velocityDrag(from: point, layout: layout))
        model.tapBox(model.song.boxes[1].id)
        model.drag(drag, verticalTravel: 100)
        #expect(model.song.boxes[0].rings[0].hits[0].velocity == 0.5)
        #expect(model.song.boxes[1].rings[0].hits[0].velocity == 1)
    }

    @Test func stepCursorGoesRound() throws {
        let model = try model()
        model.moveCursor(by: -1)
        #expect(model.cursorStep == 15)
        model.toggleCursorStep()
        #expect(model.box.rings[0].hits.map(\.step) == [15])
        model.moveCursor(by: 1)
        #expect(model.cursorStep == 0)
    }

    @Test func cursorStaysOnTheRing() throws {
        let model = try model()
        model.moveCursor(by: -1)
        model.changeStepCount(ofRing: 0, by: -8)
        #expect(model.cursorStep == 7)
    }

    // MARK: Rings

    @Test func deletingRingsKeepsTheSelection() throws {
        let model = try model()
        model.selectedRingIndex = 2
        model.deleteRing(0)
        #expect(model.selectedRingIndex == 1 && model.ring.voice == .closedHat, "The same ring stays selected")
        model.deleteRing(1)
        #expect(model.selectedRingIndex == 0 && model.ring.voice == .snare, "A neighbour takes over")
        model.deleteRing(0)
        #expect(model.box.rings.count == 1, "The last ring stays")
        #expect(model.ring.voice == .snare)
    }

    @Test func deletingARingOutsideTheSelectedOneDoesNotMoveOn() throws {
        let model = try model()
        model.selectedRingIndex = 1
        model.deleteRing(0)
        #expect(model.selectedRingIndex == 0 && model.ring.voice == .snare)
    }

    @Test func ringsStopAtEight() throws {
        let model = try model()
        for _ in 0..<10 { model.addRing(voice: .clap) }
        #expect(model.box.rings.count == 8 && !model.canAddRing)
        #expect(model.selectedRingIndex == 7)
        model.deleteRing(7)
        #expect(model.canAddRing && model.selectedRingIndex == 6)
    }

    @Test func stepCountIsOneChangeHoweverOftenItIsPressed() throws {
        let model = try model()
        for step in [4, 12] { model.edit { $0.toggleHit(boxID: $0.boxes[0].id, ring: 1, step: step) } }
        for _ in 0..<4 { model.changeStepCount(ofRing: 1, by: -1) }
        #expect(model.box.rings[1].stepCount == 12 && model.box.rings[1].hits.map(\.step) == [3, 9])
        for _ in 0..<40 { model.changeStepCount(ofRing: 1, by: -1) }
        #expect(model.box.rings[1].stepCount == 2)
    }

    @Test func newVoiceBringsItsStyleUnlessTheUserChoseOne() throws {
        let model = try model()
        model.setVoice(.ride, ofRing: 0)
        #expect(model.box.rings[0].voice == .ride && model.box.rings[0].style == .dots)
        model.setStyle(.shape, ofRing: 0)
        model.setVoice(.shaker, ofRing: 0)
        #expect(model.box.rings[0].style == .shape)
    }

    @Test func muteAndSolo() throws {
        let model = try model()
        model.toggleMute(ofRing: 1)
        #expect(!model.box.isAudible(ring: 1) && model.box.isAudible(ring: 0))
        model.toggleSolo(ofRing: 2)
        #expect(!model.box.isAudible(ring: 0) && model.box.isAudible(ring: 2))
    }

    // MARK: Tempo, meter

    @Test func meterChangeKeepsTheHits() throws {
        let model = try model()
        model.edit { $0.toggleHit(boxID: $0.boxes[0].id, ring: 0, step: 15) }
        let rings = model.box.rings
        model.setMeter(Meter(7, 8))
        #expect(model.box.meter == Meter(7, 8) && model.box.rings == rings)
    }

    @Test func tempoOfABoxWithItsOwn() throws {
        let model = try modelWithThreeBoxes(), box = model.selectedBoxID
        model.setBPM(140)
        #expect(model.song.bpm == 140 && model.bpm == 140)
        model.edit { $0.setBPMOverride(90, boxID: box) }
        #expect(model.bpm == 90)
        model.setBPM(500)
        #expect(model.bpm == 300 && model.song.bpm == 140)
    }
}

/// Keeps what it is told, and plays on a clock of its own.
@MainActor final class FakeEngine: EngineControlling {
    enum Call: Equatable { case play, stop, apply, select(UUID), queue(UUID), setMode(PlayMode) }

    var calls: [Call] = []
    var songs: [Song] = []
    var mode = PlayMode.jam
    var startedAt = 0.0
    var latency = (output: 0.0, ioBuffer: 0.0)
    var mixWithOthers = false
    private(set) var isPlaying = false
    var problem: String?
    /// Makes the next `play` fail.
    var nextProblem: String?
    /// False while the kit is still on its way.
    var isReady = true
    var isCountingIn = false
    private var boxID: UUID?
    private var queuedBoxID: UUID?

    func play() {
        calls.append(.play)
        problem = nextProblem.take()
        guard problem == nil else { return }
        isPlaying = true
        startedAt = ProcessInfo.processInfo.systemUptime
    }

    func stop() {
        calls.append(.stop)
        isPlaying = false
        queuedBoxID = nil
    }

    func select(boxID: UUID) {
        calls.append(.select(boxID))
        self.boxID = boxID
    }

    func queue(boxID: UUID) {
        calls.append(.queue(boxID))
        queuedBoxID = boxID
    }

    func setMode(_ mode: PlayMode) {
        calls.append(.setMode(mode))
        self.mode = mode
    }

    func apply(song: Song) {
        calls.append(.apply)
        songs.append(song)
    }

    func apply(kit: @escaping KitMaker.Source) {}

    /// In its first bar, with blocks that have just gone out.
    func currentPosition() -> PlaybackPosition {
        guard isPlaying, isReady, let boxID, let song = songs.last else {
            var position = PlaybackPosition.stopped
            position.mode = mode
            return position
        }
        return PlaybackPosition(isPlaying: true, absoluteBeat: 0, barStartBeat: 0, barLengthBeats: 4, bpm: song.bpm,
                                boxID: boxID, queuedBoxID: queuedBoxID, isCountIn: isCountingIn, hostTimeSeconds: startedAt,
                                mode: mode)
    }
}
