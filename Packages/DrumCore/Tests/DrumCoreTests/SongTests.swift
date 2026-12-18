import Foundation
import Testing
@testable import DrumCore

@Test func songRoundTripsThroughJSON() throws {
    let s = Song.blank(name: "T")
    let back = try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(s))
    #expect(back == s)
}

@Test func validationFlagsBadValues() {
    var s = Song.blank(name: "T"); s.bpm = 400
    s.chain.append(ChainEntry(id: UUID(), boxID: UUID(), repeats: 1))
    let issues = s.validate()
    #expect(issues.contains(.bpmOutOfRange))
    #expect(issues.contains { if case .chainReferencesMissingBox = $0 { true } else { false } })
    #expect(Song.blank(name: "ok").validate().isEmpty)
}

@Test func blankSongContents() {
    let s = Song.blank(name: "T")
    #expect(s.name == "T" && s.bpm == 100 && s.kitID == "synth" && s.countInBars == 1 && s.schemaVersion == 1)
    #expect(s.boxes.map(\.name) == ["A"])
    #expect(s.boxes[0].meter == Meter(4, 4))
    #expect(s.boxes[0].rings.map(\.voice) == [.kick, .snare, .closedHat])
    #expect(s.boxes[0].rings.allSatisfy { $0.stepCount == 16 && $0.hits.isEmpty })
    #expect(s.chain.map(\.boxID) == [s.boxes[0].id] && s.chain[0].repeats == 1)
    #expect(s.box(s.boxes[0].id) == s.boxes[0])
    #expect(s.box(UUID()) == nil)
}

@Test func fullSongRoundTripsThroughJSON() throws {
    var s = Song.blank(name: "T")
    s.boxes[0].tint = 0x2A1640
    s.boxes[0].bpmOverride = 91.5
    s.boxes[0].feel = Feel(swing: 0.62, humanizeTiming: 0.3, humanizeVelocity: 0.4)
    s.boxes[0].rings[0].upsert(Hit(step: 3, velocity: 0.45, offset: -0.21))
    s.boxes[0].rings[1].isMuted = true
    s.boxes[0].rings[2].style = .shape
    s.tempoTrainer.isOn = true
    let back = try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(s))
    #expect(back == s)
}

@Test func validationAcceptsRangeLimits() {
    for (bpm, count, repeats, swing) in [(30.0, 0, 1, 0.5), (300.0, 2, 16, 0.75)] {
        var s = Song.blank(name: "T")
        s.bpm = bpm
        s.countInBars = count
        s.chain[0].repeats = repeats
        s.boxes[0].bpmOverride = bpm
        s.boxes[0].feel.swing = swing
        #expect(s.validate().isEmpty)
    }
}

@Test func validationFlagsEachIssue() {
    func issues(_ change: (inout Song) -> Void) -> [ValidationIssue] {
        var s = Song.blank(name: "T")
        change(&s)
        return s.validate()
    }
    let valid = Song.blank(name: "T")
    var box = valid.boxes[0]
    let missing = UUID()

    #expect(issues { $0.bpm = 29.9 } == [.bpmOutOfRange])
    #expect(issues { $0.bpm = .nan } == [.bpmOutOfRange])
    #expect(issues { $0.boxes[0].bpmOverride = 301 } == [.bpmOutOfRange])
    #expect(issues { $0.boxes = []; $0.chain = [] } == [.noBoxes])
    #expect(issues { s in
        s.boxes += (0..<16).map { _ in Box(name: "B", meter: Meter(4, 4), rings: [Ring(voice: .kick, stepCount: 4)]) }
    } == [.tooManyBoxes])
    #expect(issues { $0.chain[0].boxID = missing } == [.chainReferencesMissingBox(missing)])
    #expect(issues { $0.chain[0].repeats = 0 } == [.repeatsOutOfRange])
    #expect(issues { $0.chain[0].repeats = 17 } == [.repeatsOutOfRange])
    #expect(issues { $0.countInBars = 3 } == [.countInOutOfRange])

    func boxIssues(_ change: (inout Box) -> Void) -> [ValidationIssue] {
        box = valid.boxes[0]
        change(&box)
        var s = valid
        s.boxes = [box]
        return s.validate()
    }
    #expect(boxIssues { $0.rings = (0..<9).map { _ in Ring(voice: .kick, stepCount: 4) } } == [.tooManyRings(boxID: box.id)])
    #expect(boxIssues { $0.rings = [] } == [.noRings(boxID: box.id)])
    #expect(boxIssues { $0.feel.swing = 0.76 } == [.swingOutOfRange(boxID: box.id)])
    #expect(boxIssues { $0.meter = Meter(4, 3) } == [.badMeter(boxID: box.id)])
    #expect(boxIssues { $0.meter = Meter(0, 4) } == [.badMeter(boxID: box.id)])
}

@Test func validationChecksHumanize() {
    let valid = Song.blank(name: "T")
    let issue = ValidationIssue.humanizeOutOfRange(boxID: valid.boxes[0].id)
    for (value, expected) in [(0.0, []), (1.0, []), (-0.01, [issue]), (1.01, [issue]), (.nan, [issue])] {
        var timing = valid
        timing.boxes[0].feel.humanizeTiming = value
        #expect(timing.validate() == expected, "timing \(value)")
        var velocity = valid
        velocity.boxes[0].feel.humanizeVelocity = value
        #expect(velocity.validate() == expected, "velocity \(value)")
    }
}

@Test func validationChecksTempoTrainerEvenWhenOff() {
    func issues(_ trainer: TempoTrainer) -> [ValidationIssue] {
        var s = Song.blank(name: "T")
        s.tempoTrainer = trainer
        return s.validate()
    }
    for isOn in [false, true] {
        #expect(issues(TempoTrainer(isOn: isOn, stepBPM: 1, everyLoops: 1, targetBPM: 30)).isEmpty)
        #expect(issues(TempoTrainer(isOn: isOn, stepBPM: 10, everyLoops: 32, targetBPM: 300)).isEmpty)
        for step in [0.9, 10.1, .nan] {
            #expect(issues(TempoTrainer(isOn: isOn, stepBPM: step)) == [.tempoTrainerOutOfRange], "step \(step)")
        }
        for loops in [0, 33] {
            #expect(issues(TempoTrainer(isOn: isOn, everyLoops: loops)) == [.tempoTrainerOutOfRange], "loops \(loops)")
        }
        for target in [29.9, 300.1, .nan] {
            #expect(issues(TempoTrainer(isOn: isOn, targetBPM: target)) == [.tempoTrainerOutOfRange], "target \(target)")
        }
    }
}
