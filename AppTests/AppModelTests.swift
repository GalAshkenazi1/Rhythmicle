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
        model.setPlayMode(.chain)
        engine.calls = []
        model.play()
        #expect(engine.calls == [.play])
    }

    @Test func queueingLeavesChainMode() throws {
        let model = try modelWithThreeBoxes(), b = model.song.boxes[1].id
        model.setPlayMode(.chain)
        #expect(model.playMode == .chain && engine.mode == .chain)
        model.tapBox(b)
        #expect(model.playMode == .chain, "While stopped a tap only chooses where to start")
        model.play()
        engine.calls = []
        model.tapBox(b)
        #expect(engine.calls == [.queue(b)])
        #expect(model.playMode == .jam && engine.mode == .jam)
    }

    /// Each time the engine is told, it starts the chain from its top.
    @Test func choosingChainTwiceDoesNotRestartIt() throws {
        let model = try modelWithThreeBoxes()
        engine.calls = []
        model.setPlayMode(.chain)
        model.play()
        model.setPlayMode(.chain)
        #expect(engine.calls == [.setMode(.chain), .play])
        model.setPlayMode(.jam)
        model.setPlayMode(.jam)
        #expect(engine.calls.suffix(2) == [.play, .setMode(.jam)])
        model.setPlayMode(.chain)
        model.load(.blank(name: "Other"))
        #expect(model.playMode == .jam)
    }

    @Test func tappingTheQueuedBoxAgainCancels() throws {
        let model = try modelWithThreeBoxes(), a = model.song.boxes[0].id, b = model.song.boxes[1].id
        model.play()
        model.tapBox(b)
        #expect(model.playback.state(of: b, shown: model.selectedBoxID) == .next)
        model.tapBox(b)
        #expect(model.playback.state(of: b, shown: model.selectedBoxID) == .plain)
        #expect(model.playback.state(of: a, shown: model.selectedBoxID) == .current)
        #expect(model.selectedBoxID == b, "It stays on screen")
    }

    /// It is shown, but an empty box must not cut into what is playing.
    @Test func anAddedBoxIsShownNotQueued() throws {
        let model = try modelWithThreeBoxes(), a = model.song.boxes[0].id
        model.play()
        engine.calls = []
        model.addBox()
        #expect(model.selectedBoxID == model.song.boxes[3].id)
        model.addBox(duplicating: a)
        #expect(model.selectedBoxID == model.song.boxes[1].id)
        #expect(engine.calls == [.apply, .apply])
        for _ in 0..<20 { model.addBox() }
        #expect(model.song.boxes.count == 16 && !model.canAddBox)
        #expect(model.selectedBoxID == model.song.boxes[15].id)
    }

    // MARK: Chain

    /// Boxes A, B, C and D; the chain is A twice, B, A.
    private func modelWithChain() throws -> AppModel {
        var song = Song.blank(name: "Test")
        for _ in 0..<3 { song.addBox(duplicating: nil) }
        song.setRepeats(2, at: 0)
        song.appendChainEntry(boxID: song.boxes[1].id, repeats: 1)
        song.appendChainEntry(boxID: song.boxes[0].id, repeats: 1)
        return try model(song)
    }

    @Test func theChainSaysWhereItStarts() throws {
        let model = try modelWithChain(), boxes = model.song.boxes.map(\.id), chain = model.song.chain.map(\.id)
        #expect(model.firstChainEntry(model.playback) == nil, "Nowhere in Jam mode")
        model.tapBox(boxes[1])
        model.setPlayMode(.chain)
        #expect(model.firstChainEntry(model.playback) == chain[0], "At its top, whatever is on screen")
        model.tapBox(boxes[1])
        #expect(model.firstChainEntry(model.playback) == chain[1], "Unless a box is tapped")
        model.tapBox(boxes[3])
        #expect(model.firstChainEntry(model.playback) == chain[0], "That is in the chain")

        model.tapBox(boxes[1])
        engine.isCountingIn = true
        model.play()
        #expect(model.firstChainEntry(model.playback) == chain[1], "Also during the count-in")
        engine.isCountingIn = false
        engine.chainEntryID = chain[1]
        #expect(model.firstChainEntry(model.playback) == nil, "It has started")

        model.tapBox(boxes[3])
        engine.chainEntryID = nil
        model.setPlayMode(.chain)
        #expect(model.firstChainEntry(model.playback) == chain[0], "Waits for the bar line")
        model.edit { $0.chain = [] }
        #expect(model.firstChainEntry(model.playback) == nil)
    }

    /// The position is that of the latest block, and may be a bar ahead of the ear.
    @Test func chainPlaceFollowsTheEar() throws {
        let song = try modelWithChain().song, chain = song.chain, a = song.boxes[0].id, b = song.boxes[1].id
        func place(_ entry: Int, repeat index: Int, heard: UUID, isPreviousBar: Bool, mode: PlayMode = .chain) -> ChainPlace? {
            var position = PlaybackPosition.stopped
            (position.isPlaying, position.mode, position.barStartBeat) = (true, mode, 8)
            (position.boxID, position.chainEntryID) = (chain[entry].boxID, chain[entry].id)
            (position.repeatIndex, position.repeatCount) = (index, chain[entry].repeats)
            return Playback(position: position, heard: HeardPosition(
                boxID: heard, beatInBar: 0, barLength: 4, barStartBeat: isPreviousBar ? 4 : 8, bpm: 100,
                isCountIn: false)).chainPlace(in: song)
        }
        #expect(place(0, repeat: 1, heard: a, isPreviousBar: false) == ChainPlace(entryID: chain[0].id, bar: 2, bars: 2))
        #expect(place(0, repeat: 1, heard: a, isPreviousBar: true) == ChainPlace(entryID: chain[0].id, bar: 1, bars: 2))
        #expect(place(1, repeat: 0, heard: a, isPreviousBar: true) == ChainPlace(entryID: chain[0].id, bar: 2, bars: 2))
        #expect(place(0, repeat: 0, heard: a, isPreviousBar: true) == ChainPlace(entryID: chain[2].id, bar: 1, bars: 1))
        #expect(place(1, repeat: 0, heard: b, isPreviousBar: true) == nil, "Not the box that came before it")
        #expect(place(0, repeat: 0, heard: a, isPreviousBar: false, mode: .jam) == nil)
    }

    // MARK: Tempo trainer

    @Test func switchingTheTrainerOnGivesItSomethingToDo() throws {
        let model = try model()
        model.setBPM(140)
        model.setTrainer(isOn: true)
        #expect(model.song.tempoTrainer == TempoTrainer(isOn: true, targetBPM: 140), "Not below the song's tempo")
        model.changeTrainerTarget(by: -1)
        #expect(model.song.tempoTrainer.targetBPM == 140)
        model.changeTrainerTarget(by: 1)
        #expect(model.song.tempoTrainer.targetBPM == 141)
        model.setBPM(150)
        model.changeTrainerTarget(by: 1)
        #expect(model.song.tempoTrainer.targetBPM == 151, "One step up is always above the song's tempo")
        model.setBPM(300)
        model.changeTrainerTarget(by: 1)
        #expect(model.song.tempoTrainer.targetBPM == 300)
    }

    /// What the card says while box A is heard at `bpm`, of which the trainer has added `increase`. Nil while stopped.
    private func progress(_ song: Song, _ bpm: Double? = nil, increase: Double = 0) -> TrainerProgress {
        TrainerProgress(song: song, playback: Playback(position: .stopped, heard: bpm.map {
            HeardPosition(boxID: song.boxes[0].id, beatInBar: 0, barLength: 4, barStartBeat: 0, bpm: $0, isCountIn: false,
                          trainerIncrease: increase)
        }))
    }

    private func song(bpm: Double, step: Double, loops: Int, target: Double) -> Song {
        var song = Song.blank(name: "Test")
        song.setBPM(bpm)
        song.setTempoTrainer(TempoTrainer(isOn: true, stepBPM: step, everyLoops: loops, targetBPM: target))
        return song
    }

    @Test func trainerProgress() {
        var song = song(bpm: 96, step: 2, loops: 4, target: 120)
        #expect(progress(song).fraction == 0 && progress(song).caption == "96 now, 120 in 48 loops")
        let quarter = progress(song, 102, increase: 6)
        #expect(quarter.fraction == 0.25 && quarter.caption == "102 now, 120 in up to 36 loops")
        let end = progress(song, 120, increase: 24)
        #expect(end.fraction == 1 && end.caption == "120 reached")
        song.tempoTrainer.everyLoops = 1
        #expect(progress(song, 118, increase: 22).caption == "118 now, 120 in up to 1 loop")
        song.setBPMOverride(60, boxID: song.boxes[0].id)
        let own = progress(song, 66, increase: 6)
        #expect(own.fraction == 0.25, "A box with its own tempo gets the same increase")
        #expect(own.caption == "66 now, because box A has its own tempo")
        song.setBPM(130)
        #expect(progress(song).fraction == 0)
        #expect(progress(song).caption == "The song is already at 130 BPM. Choose a higher one.")
    }

    /// What the trainer has added is kept until playback stops, whatever happens to the song meanwhile.
    @Test func theCardShowsTheTempoThatIsPlayed() {
        var song = song(bpm: 200, step: 10, loops: 1, target: 220)
        song.setBPM(215)
        let beyond = progress(song, 235, increase: 20)
        #expect(beyond.caption == "235 now, until you stop" && beyond.fraction == 1)
        #expect(progress(song).caption == "215 now, 220 in 1 loop")
        song.tempoTrainer.isOn = false
        #expect(progress(song, 235, increase: 20).caption == "235 now, until you stop")
        #expect(progress(song).caption == "Adds 10 BPM every 1 loop")
        #expect(progress(song, 215).caption == "Adds 10 BPM every 1 loop")
        song.setBPM(150)
        #expect(progress(song, 170, increase: 20).caption == "170 now, until you stop")

        song.setBPM(200)
        song.setTempoTrainer(TempoTrainer(isOn: true, stepBPM: 10, everyLoops: 1, targetBPM: 210))
        #expect(progress(song, 220, increase: 20).caption == "220 now, until you stop", "A target that is already passed")
        song.setBPM(215)
        #expect(progress(song, 235, increase: 20).caption == "235 now, until you stop", "Also if the song is past it")
    }

    /// The bar that is heard keeps its tempo to its end, the trainer's way to the target does not depend on it.
    @Test func anEditOfTheTempoDoesNotUpsetTheProgress() {
        var song = song(bpm: 100, step: 5, loops: 2, target: 140)
        song.setBPM(120)
        let progress = progress(song, 110, increase: 10)
        #expect(progress.fraction == 0.5 && progress.caption == "110 now, 140 in up to 4 loops")
        song.setBPM(130)
        #expect(self.progress(song, 110, increase: 10).caption == "110 now, 140 from the next bar")
    }

    @Test func theFastestSongHasNoHigherTarget() {
        let song = song(bpm: 300, step: 2, loops: 4, target: 300)
        #expect(progress(song).caption == "The song is already at 300 BPM, as fast as it gets.")
    }

    @Test func theHintOnBoxesSaysWhatATapDoes() throws {
        let model = try modelWithThreeBoxes()
        #expect(model.boxesHint == "Tap a box to start with it. Hold it to rename, copy or delete it.")
        model.setPlayMode(.chain)
        #expect(model.boxesHint == "Tap a box of the chain to start there. Hold any box to rename, copy or delete it.")
        model.play()
        #expect(model.boxesHint == "Tap a box to leave the chain and play it next.")
        model.setPlayMode(.jam)
        #expect(model.boxesHint == "Tap a box to play it next. It starts when the current bar ends.")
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
    var chainEntryID: UUID?
    private(set) var selectedBoxID: UUID?
    private var boxID: UUID?
    private var queuedBoxID: UUID?

    func play() {
        calls.append(.play)
        problem = nextProblem.take()
        guard problem == nil else { return }
        isPlaying = true
        selectedBoxID = nil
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
        selectedBoxID = boxID
    }

    func queue(boxID: UUID) {
        calls.append(.queue(boxID))
        queuedBoxID = queuedBoxID == boxID ? nil : boxID
        mode = .jam
    }

    func setMode(_ mode: PlayMode) {
        calls.append(.setMode(mode))
        self.mode = mode
        guard mode == .chain else { return }
        selectedBoxID = nil
        queuedBoxID = nil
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
                                mode: mode, chainEntryID: chainEntryID)
    }
}
