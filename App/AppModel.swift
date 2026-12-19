import CoreGraphics
import DrumCore
import Foundation
import Observation

/// What screens and models use of `EngineController`, which explains each of these.
@MainActor protocol EngineControlling: AnyObject {
    var isPlaying: Bool { get }
    var problem: String? { get }
    var latency: (output: Double, ioBuffer: Double) { get }
    var mixWithOthers: Bool { get set }
    var selectedBoxID: UUID? { get }
    func play()
    func stop()
    func select(boxID: UUID)
    func queue(boxID: UUID)
    func setMode(_ mode: PlayMode)
    func apply(song: Song)
    func apply(kit: @escaping KitMaker.Source)
    func currentPosition() -> PlaybackPosition
}

extension EngineController: EngineControlling {}

/// The open song, what the user is looking at, and the way to the engine. Every change of the song goes through `edit`.
@MainActor @Observable final class AppModel {
    private(set) var song: Song
    /// The box on screen. Playing on to another box does not change it: the user stays where he is editing.
    var selectedBoxID: UUID { didSet { keepSelectionValid() } }
    var selectedRingIndex = 0 { didSet { keepSelectionValid() } }
    /// The step that the step buttons and VoiceOver act on, on the selected ring.
    private(set) var cursorStep = 0
    /// The engine's mode, which only changes by what is done here. Asking the engine instead would show the old one for a
    /// moment after each change.
    private(set) var playMode = PlayMode.jam
    /// Dragging a hit up or down changes how loud it is.
    var velocityMode = false

    @ObservationIgnored private let store: SongStore
    @ObservationIgnored private let presets: [Preset]
    private let engine: any EngineControlling
    @ObservationIgnored private var stepCountRun = StepCountRun()

    /// - Parameter song: Nil starts with the Rock preset.
    init(store: SongStore, engine: any EngineControlling, presets: [Preset], song: Song? = nil) {
        self.store = store
        self.engine = engine
        self.presets = presets
        let song = song ?? presets.first { $0.id == "rock" }?.makeSong() ?? .blank(name: "New song")
        self.song = song
        selectedBoxID = song.boxes[0].id
        load(song)
    }

    // MARK: Song

    /// Applies a change, and sends it to the engine.
    func edit(_ change: (inout Song) -> Void) {
        var edited = song
        change(&edited)
        guard edited != song else { return }
        let boxIndex = song.boxes.firstIndex { $0.id == selectedBoxID } ?? 0
        let ringID = ring.id
        song = edited
        if song.box(selectedBoxID) == nil { selectedBoxID = song.boxes[min(boxIndex, song.boxes.count - 1)].id }
        // Rings before it may have gone.
        if let index = box.rings.firstIndex(where: { $0.id == ringID }) { selectedRingIndex = index }
        keepSelectionValid()
        engine.apply(song: song)
        // Task 19: restart the autosave timer here, which saves to `store`.
    }

    /// Opens another song, in Jam mode.
    func load(_ song: Song) {
        engine.stop()
        self.song = song
        selectedBoxID = song.boxes[0].id
        selectedRingIndex = 0
        cursorStep = 0
        engine.apply(song: song)
        playMode = .jam
        engine.setMode(.jam)
        engine.select(boxID: selectedBoxID)
    }

    /// Songs do not store a genre; one that still has its preset's name has that preset's.
    var genre: String? { presets.first { $0.name == song.name }?.genre }

    // MARK: Selection

    var box: Box { song.box(selectedBoxID) ?? song.boxes[0] }
    var ring: Ring { box.rings[min(selectedRingIndex, box.rings.count - 1)] }

    private func keepSelectionValid() {
        let index = min(max(0, selectedRingIndex), box.rings.count - 1)
        if index != selectedRingIndex { selectedRingIndex = index }
        let step = min(cursorStep, ring.stepCount - 1)
        if step != cursorStep { cursorStep = step }
    }

    func moveCursor(by steps: Int) {
        let count = ring.stepCount
        cursorStep = ((cursorStep + steps) % count + count) % count
    }

    func toggleCursorStep() {
        toggle(StepTarget(ring: selectedRingIndex, step: cursorStep))
    }

    /// Selects its ring too, so that the step buttons and a tap outside the circle go on from there.
    private func toggle(_ target: StepTarget) {
        selectedRingIndex = target.ring
        cursorStep = target.step
        edit { $0.toggleHit(boxID: selectedBoxID, ring: target.ring, step: target.step) }
    }

    // MARK: Playback

    var isPlaying: Bool { engine.isPlaying }
    /// Why there is no sound. `play` tries again.
    var problem: String? { engine.problem }

    var latencyModel: LatencyModel {
        // The user's own offset comes with the settings (Task 19).
        LatencyModel(outputLatency: engine.latency.output, ioBufferDuration: engine.latency.ioBuffer)
    }

    /// Where playback is right now. It changes all the time without telling anyone, so while playing a view has to ask
    /// again for each frame.
    var playback: Playback {
        let position = engine.currentPosition()
        return Playback(position: position,
                        heard: position.heard(at: ProcessInfo.processInfo.systemUptime, latency: latencyModel.total))
    }

    /// "BPM", or why nothing is heard yet.
    var playbackCaption: String {
        let playback = playback
        if isPlaying, !playback.position.isPlaying { return "Getting ready" }
        return playback.heard?.isCountIn == true ? "Count-in" : "BPM"
    }

    /// In Jam mode the box on screen is the one that starts. In Chain mode that would keep the chain from ever starting
    /// at its top, so there only a box tapped while stopped counts, which the engine knows already.
    func play() {
        if playMode == .jam { engine.select(boxID: selectedBoxID) }
        engine.play()
    }

    func stop() { engine.stop() }

    /// Shows the box. While playing it also takes over at the next bar line, as the owner chose (question 19).
    func tapBox(_ id: UUID) {
        guard song.box(id) != nil else { return }
        selectedBoxID = id
        guard engine.isPlaying else { return engine.select(boxID: id) }
        engine.queue(boxID: id)
        playMode = .jam // Queueing leaves the chain.
    }

    /// What `tapBox` does now, in words.
    var boxesHint: String {
        switch (isPlaying, playMode) {
        case (false, .jam): "Tap a box to start with it. Hold it to rename, copy or delete it."
        // A box outside the chain only comes on screen.
        case (false, .chain): "Tap a box of the chain to start there. Hold any box to rename, copy or delete it."
        case (true, .jam): "Tap a box to play it next. It starts when the current bar ends."
        case (true, .chain): "Tap a box to leave the chain and play it next."
        }
    }

    /// Choosing the mode that is already on does nothing: the engine would start the chain from its top again.
    func setPlayMode(_ mode: PlayMode) {
        guard mode != playMode else { return }
        playMode = mode
        engine.setMode(mode)
    }

    // MARK: Boxes

    var canAddBox: Bool { song.boxes.count < Limits.maxBoxes }

    /// Shows the new box, but does not queue it: it is usually empty.
    func addBox(duplicating original: UUID? = nil) {
        var added: UUID?
        edit { added = $0.addBox(duplicating: original) }
        if let added { selectedBoxID = added }
    }

    // MARK: Chain

    /// In Chain mode the entry that plays first: after the next play, or while playing after the next bar line. Nil once
    /// the chain is running.
    func firstChainEntry(_ playback: Playback) -> UUID? {
        guard playMode == .chain else { return nil }
        func entry(of boxID: UUID?) -> UUID? { (song.chain.first { $0.boxID == boxID } ?? song.chain.first)?.id }
        guard let heard = playback.heard else { return entry(of: engine.selectedBoxID) }
        if heard.isCountIn { return entry(of: heard.boxID) }
        return playback.position.chainEntryID == nil ? entry(of: nil) : nil
    }

    // MARK: Tempo trainer

    /// A target below the song's tempo would leave the trainer nothing to do, so switching it on raises that.
    func setTrainer(isOn: Bool) {
        editTrainer {
            $0.isOn = isOn
            if isOn { $0.targetBPM = max($0.targetBPM, song.trainerTargets.lowerBound) }
        }
    }

    func changeTrainerTarget(by bpm: Double) {
        let range = song.trainerTargets
        editTrainer {
            // One that a faster song has overtaken goes on from the song's tempo.
            let target = max($0.targetBPM.rounded(), range.lowerBound) + bpm
            $0.targetBPM = min(max(target, range.lowerBound), range.upperBound)
        }
    }

    func editTrainer(_ change: (inout TempoTrainer) -> Void) {
        var trainer = song.tempoTrainer
        change(&trainer)
        edit { $0.setTempoTrainer(trainer) }
    }

    // MARK: Circle

    /// Toggles the step that was tapped. Outside the circle that is a step of the selected ring; question 18a: with nil
    /// instead of `selectedRingIndex` a tap there does nothing.
    func tapCircle(at point: CGPoint, layout: CircleLayout) {
        guard let target = box.target(at: point, layout: layout, outerRing: selectedRingIndex) else { return }
        toggle(target)
    }

    struct HitDrag {
        fileprivate var boxID: UUID
        fileprivate var target: StepTarget
        fileprivate var velocity: VelocityDrag
    }

    /// Nil unless in velocity mode and on a hit.
    func velocityDrag(from point: CGPoint, layout: CircleLayout) -> HitDrag? {
        guard velocityMode, let target = box.target(at: point, layout: layout, outerRing: nil),
              let hit = box.rings[target.ring].hit(at: target.step) else { return nil }
        selectedRingIndex = target.ring
        cursorStep = target.step
        return HitDrag(boxID: selectedBoxID, target: target, velocity: VelocityDrag(start: hit.velocity))
    }

    func drag(_ drag: HitDrag, verticalTravel: CGFloat) {
        let velocity = drag.velocity.velocity(verticalTravel: verticalTravel)
        edit { $0.setVelocity(velocity, boxID: drag.boxID, ring: drag.target.ring, step: drag.target.step) }
    }

    /// The same without a drag, for VoiceOver.
    func changeCursorVelocity(by amount: Double) {
        guard let hit = ring.hit(at: cursorStep) else { return }
        edit {
            $0.setVelocity(hit.velocity + amount, boxID: selectedBoxID, ring: selectedRingIndex, step: cursorStep)
        }
    }

    // MARK: Tempo, meter, feel

    /// Of the box on screen: its own tempo if it has one, otherwise the song's.
    var bpm: Double { box.bpmOverride ?? song.bpm }

    func setBPM(_ bpm: Double) {
        if box.bpmOverride == nil {
            edit { $0.setBPM(bpm) }
        } else {
            edit { $0.setBPMOverride(bpm, boxID: selectedBoxID) }
        }
    }

    func setMeter(_ meter: Meter) { edit { $0.setMeter(meter, boxID: selectedBoxID) } }
    func setFeel(_ feel: Feel) { edit { $0.setFeel(feel, boxID: selectedBoxID) } }

    // MARK: Rings

    var canAddRing: Bool { box.rings.count < Limits.maxRings }

    func addRing(voice: VoiceRole) {
        guard canAddRing else { return }
        edit { $0.addRing(voice: voice, boxID: selectedBoxID) }
        selectedRingIndex = box.rings.count - 1
    }

    func deleteRing(_ index: Int) { edit { $0.removeRing(at: index, boxID: selectedBoxID) } }

    func changeStepCount(ofRing index: Int, by steps: Int) {
        editRing(index) { $0 = stepCountRun.change($0, to: $0.stepCount + steps) }
    }

    /// A ring that looks the way its voice usually does goes on looking like its voice.
    func setVoice(_ voice: VoiceRole, ofRing index: Int) {
        editRing(index) {
            if $0.style == $0.voice.defaultStyle { $0.style = voice.defaultStyle }
            $0.voice = voice
        }
    }

    func setStyle(_ style: RingStyle, ofRing index: Int) { editRing(index) { $0.style = style } }
    func toggleMute(ofRing index: Int) { editRing(index) { $0.isMuted.toggle() } }
    func toggleSolo(ofRing index: Int) { editRing(index) { $0.isSoloed.toggle() } }

    private func editRing(_ index: Int, _ change: (inout Ring) -> Void) {
        guard box.rings.indices.contains(index) else { return }
        var ring = box.rings[index]
        change(&ring)
        edit { $0.replaceRing(ring, boxID: selectedBoxID) }
    }
}

/// One look at playback.
struct Playback: Equatable {
    enum BoxState { case plain, current, next }

    var position: PlaybackPosition
    /// Nil while stopped, and until the first sound.
    var heard: HeardPosition?

    static let stopped = Playback(position: .stopped, heard: nil)

    /// The same for as long as nothing happens but time going by, for views that show no clock.
    var withoutClock: Playback {
        var copy = self
        (copy.position.absoluteBeat, copy.position.hostTimeSeconds) = (position.barStartBeat, 0)
        copy.heard?.beatInBar = 0
        return copy
    }

    /// How a box is marked. The current box is the one that is heard, or before that the one on screen. If the one that is
    /// heard has been deleted, none is.
    func state(of boxID: UUID, shown: UUID) -> BoxState {
        guard let heard else { return boxID == shown ? .current : .plain }
        if boxID == heard.boxID { return .current }
        if boxID == position.queuedBoxID { return .next }
        // Between the end of the bar and the moment that reaches the ear, the new box is no longer queued.
        return position.mode == .jam && boxID == position.boxID ? .next : .plain
    }

    /// Nil outside the chain.
    func chainPlace(in song: Song) -> ChainPlace? {
        guard position.mode == .chain, let heard, !heard.isCountIn, let entryID = position.chainEntryID else { return nil }
        if heard.barStartBeat == position.barStartBeat {
            return ChainPlace(entryID: entryID, bar: position.repeatIndex + 1, bars: position.repeatCount)
        }
        // The bar before is still heard, which is either this entry's or the last one of the entry before.
        if position.repeatIndex > 0 {
            return ChainPlace(entryID: entryID, bar: position.repeatIndex, bars: position.repeatCount)
        }
        guard let index = song.chain.firstIndex(where: { $0.id == entryID }) else { return nil }
        let entry = song.chain[(index + song.chain.count - 1) % song.chain.count]
        guard entry.boxID == heard.boxID else { return nil }
        return ChainPlace(entryID: entry.id, bar: entry.repeats, bars: entry.repeats)
    }
}

/// Which bar of which chain entry is heard, counted from 1.
struct ChainPlace: Equatable {
    var entryID: UUID
    var bar: Int
    var bars: Int
}
