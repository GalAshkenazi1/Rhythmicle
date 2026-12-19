import Testing
@testable import DrumCore

@Suite struct TrainerOutlookTests {
    private func song(bpm: Double, step: Double, loops: Int, target: Double) -> Song {
        var song = Song.blank(name: "Test")
        song.setBPM(bpm)
        song.setTempoTrainer(TempoTrainer(isOn: true, stepBPM: step, everyLoops: loops, targetBPM: target))
        return song
    }

    @Test func targetsStartAtTheSongsTempo() {
        #expect(song(bpm: 96, step: 2, loops: 4, target: 120).trainerTargets == 96...300)
        #expect(song(bpm: 96.2, step: 2, loops: 4, target: 120).trainerTargets == 97...300)
        #expect(song(bpm: 300, step: 2, loops: 4, target: 120).trainerTargets == 300...300)
    }

    @Test func loopsLeft() {
        let song = song(bpm: 96, step: 2, loops: 4, target: 120)
        #expect(song.trainerLoopsLeft() == 48)
        #expect(song.trainerLoopsLeft(increase: 10) == 28)
        #expect(song.trainerLoopsLeft(increase: 24) == 0)
        #expect(self.song(bpm: 130, step: 2, loops: 4, target: 120).trainerLoopsLeft() == 0)
    }

    /// The number shown is the number played, also when the last step is a short one.
    @Test(arguments: [(96.0, 2.0, 4, 120.0), (100, 3, 1, 110), (99.5, 0.1 + 1, 2, 120), (39.9, 10, 3, 121.3)])
    func loopsLeftIsWhatTheTransportPlays(bpm: Double, step: Double, loops: Int, target: Double) {
        let song = song(bpm: bpm, step: step, loops: loops, target: target)
        var transport = Transport(song: song, includeCountIn: false)
        var played = 0
        while transport.nextBar().bpm < target, played < 1_000 { played += 1 }
        #expect(played == song.trainerLoopsLeft())
    }
}
