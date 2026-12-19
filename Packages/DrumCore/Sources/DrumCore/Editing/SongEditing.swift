import Foundation

/// Every edit the app makes to a song. A valid song stays valid whatever is passed in: numbers are clamped to their
/// range, NaN and unsupported meters are ignored, and so is a box, ring or chain entry that does not exist.
///
/// None of these change `updatedAt`; the app sets it when saving.
extension Song {
    // MARK: Song

    /// Spaces and line breaks around the name are removed; a name with nothing else in it is ignored.
    public mutating func rename(to name: String) {
        if let name = name.trimmed { self.name = name }
    }

    public mutating func setBPM(_ bpm: Double) {
        guard !bpm.isNaN else { return }
        self.bpm = bpm.clamped(to: Limits.bpm)
    }

    public mutating func setCountInBars(_ bars: Int) {
        countInBars = bars.clamped(to: Limits.countInBars)
    }

    /// Nil puts back the trainer of a new song, which is off. A value that is NaN keeps its current setting; the
    /// others still change.
    public mutating func setTempoTrainer(_ trainer: TempoTrainer?) {
        guard let trainer else {
            tempoTrainer = TempoTrainer()
            return
        }
        tempoTrainer.isOn = trainer.isOn
        tempoTrainer.everyLoops = trainer.everyLoops.clamped(to: Limits.trainerLoops)
        if !trainer.stepBPM.isNaN { tempoTrainer.stepBPM = trainer.stepBPM.clamped(to: Limits.trainerStepBPM) }
        if !trainer.targetBPM.isNaN { tempoTrainer.targetBPM = trainer.targetBPM.clamped(to: Limits.bpm) }
    }

    public mutating func setKitID(_ id: String) {
        kitID = id
    }

    // MARK: Hits

    /// Adds a full-velocity hit, or removes the one already there.
    public mutating func toggleHit(boxID: UUID, ring: Int, step: Int) {
        editRing(ring, boxID: boxID) { $0.toggle(step: step) }
    }

    /// Does nothing on an empty step.
    public mutating func setVelocity(_ velocity: Double, boxID: UUID, ring: Int, step: Int) {
        guard !velocity.isNaN else { return }
        editRing(ring, boxID: boxID) { $0.setVelocity(velocity, step: step) }
    }

    /// Inserts the hit, replacing any hit on the same step.
    public mutating func upsertHit(_ hit: Hit, boxID: UUID, ring: Int) {
        guard !hit.velocity.isNaN, !hit.offset.isNaN else { return }
        editRing(ring, boxID: boxID) { $0.upsert(hit) }
    }

    // MARK: Rings

    /// Moves the ring's hits to the nearest steps of the new count, see `Ring.setStepCount(_:)`.
    public mutating func setStepCount(_ stepCount: Int, boxID: UUID, ring: Int) {
        editRing(ring, boxID: boxID) { $0.setStepCount(stepCount) }
    }

    public mutating func setStyle(_ style: RingStyle, boxID: UUID, ring: Int) {
        editRing(ring, boxID: boxID) { $0.style = style }
    }

    /// Adds an empty 16-step ring inside the others. False if the box already has 8 rings.
    @discardableResult
    public mutating func addRing(voice: VoiceRole, boxID: UUID) -> Bool {
        guard let box = boxIndex(boxID), boxes[box].rings.count < Limits.maxRings else { return false }
        boxes[box].rings.append(Ring(voice: voice, stepCount: 16))
        return true
    }

    /// False if it is the box's last ring.
    @discardableResult
    public mutating func removeRing(at index: Int, boxID: UUID) -> Bool {
        guard let box = boxIndex(boxID), boxes[box].rings.count > 1, boxes[box].rings.indices.contains(index)
        else { return false }
        boxes[box].rings.remove(at: index)
        return true
    }

    /// Replaces the ring that has the same id; does nothing if the box has none.
    public mutating func replaceRing(_ ring: Ring, boxID: UUID) {
        editBox(boxID) { box in
            guard let index = box.rings.firstIndex(where: { $0.id == ring.id }) else { return }
            box.rings[index] = ring
        }
    }

    /// `to` is the ring's index after the move: in [A, B, C], moving 0 to 2 gives [B, C, A]. SwiftUI's `onMove` counts
    /// differently: its destination is an index before the move, so it would say 3 here.
    public mutating func moveRing(from: Int, to: Int, boxID: UUID) {
        editBox(boxID) { $0.rings.moveElement(from: from, to: to) }
    }

    // MARK: Boxes

    /// Adds a box named with the first unused letter from A to P and returns its id. Nil if the song already has 16
    /// boxes, or if the box to duplicate does not exist. The chain is left alone.
    ///
    /// A duplicate goes right after its original. With `duplicating` nil, a blank box goes at the end: the first box's
    /// meter, with empty kick, snare and closed hat rings.
    @discardableResult
    public mutating func addBox(duplicating originalID: UUID?) -> UUID? {
        guard boxes.count < Limits.maxBoxes else { return nil }
        var box: Box
        let index: Int
        if let originalID {
            guard let original = boxIndex(originalID) else { return nil }
            box = boxes[original]
            box.id = UUID()
            for ring in box.rings.indices { box.rings[ring].id = UUID() }
            index = original + 1
        } else {
            let voices: [VoiceRole] = [.kick, .snare, .closedHat]
            box = Box(name: "", meter: boxes.first?.meter ?? Meter(4, 4),
                      rings: voices.map { Ring(voice: $0, stepCount: 16) })
            index = boxes.count
        }
        box.name = firstUnusedLetter
        boxes.insert(box, at: index)
        return box.id
    }

    /// Also removes the box's chain entries. False if it is the song's last box.
    @discardableResult
    public mutating func deleteBox(_ id: UUID) -> Bool {
        guard boxes.count > 1, let index = boxIndex(id) else { return false }
        boxes.remove(at: index)
        chain.removeAll { $0.boxID == id }
        return true
    }

    /// As with the song's name: trimmed, and ignored if nothing is left.
    public mutating func renameBox(_ id: UUID, to name: String) {
        guard let name = name.trimmed else { return }
        editBox(id) { $0.name = name }
    }

    public mutating func setMeter(_ meter: Meter, boxID: UUID) {
        guard meter.isValid else { return }
        editBox(boxID) { $0.meter = meter }
    }

    /// Nil makes the box follow the song's tempo.
    public mutating func setBPMOverride(_ bpm: Double?, boxID: UUID) {
        if let bpm, bpm.isNaN { return }
        editBox(boxID) { $0.bpmOverride = bpm?.clamped(to: Limits.bpm) }
    }

    /// A value that is NaN keeps its current setting; the others still change.
    public mutating func setFeel(_ feel: Feel, boxID: UUID) {
        editBox(boxID) { box in
            if !feel.swing.isNaN { box.feel.swing = feel.swing.clamped(to: Limits.swing) }
            if !feel.humanizeTiming.isNaN {
                box.feel.humanizeTiming = feel.humanizeTiming.clamped(to: Limits.humanize)
            }
            if !feel.humanizeVelocity.isNaN {
                box.feel.humanizeVelocity = feel.humanizeVelocity.clamped(to: Limits.humanize)
            }
        }
    }

    /// 0xRRGGBB, or nil for no tint.
    public mutating func setTint(_ tint: UInt32?, boxID: UUID) {
        editBox(boxID) { $0.tint = tint }
    }

    // MARK: Chain

    public mutating func appendChainEntry(boxID: UUID, repeats: Int) {
        guard boxIndex(boxID) != nil else { return }
        chain.append(ChainEntry(boxID: boxID, repeats: repeats.clamped(to: Limits.repeats)))
    }

    public mutating func removeChainEntry(at index: Int) {
        guard chain.indices.contains(index) else { return }
        chain.remove(at: index)
    }

    /// `to` is the entry's index after the move: in [A, B, C], moving 0 to 2 gives [B, C, A]. SwiftUI's `onMove` counts
    /// differently: its destination is an index before the move, so it would say 3 here.
    public mutating func moveChainEntry(from: Int, to: Int) {
        chain.moveElement(from: from, to: to)
    }

    public mutating func setRepeats(_ repeats: Int, at index: Int) {
        guard chain.indices.contains(index) else { return }
        chain[index].repeats = repeats.clamped(to: Limits.repeats)
    }

    // MARK: Helpers

    private func boxIndex(_ id: UUID) -> Int? {
        boxes.firstIndex { $0.id == id }
    }

    private mutating func editBox(_ id: UUID, _ edit: (inout Box) -> Void) {
        guard let index = boxIndex(id) else { return }
        edit(&boxes[index])
    }

    private mutating func editRing(_ index: Int, boxID: UUID, _ edit: (inout Ring) -> Void) {
        editBox(boxID) { box in
            guard box.rings.indices.contains(index) else { return }
            edit(&box.rings[index])
        }
    }

    /// There are as many letters as boxes, so one is always free while there is room for another box.
    private var firstUnusedLetter: String {
        let used = Set(boxes.map(\.name))
        return "ABCDEFGHIJKLMNOP".map(String.init).first { !used.contains($0) } ?? ""
    }
}

private extension String {
    /// Without spaces and line breaks around it. Nil if nothing is left.
    var trimmed: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension Array {
    /// Does nothing if either index is out of range.
    mutating func moveElement(from: Int, to: Int) {
        guard indices.contains(from), indices.contains(to), from != to else { return }
        insert(remove(at: from), at: to)
    }
}
