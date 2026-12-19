import Testing
@testable import DrumCircle

@Suite struct PlaybackRulesTests {
    private let speaker = AudioOutput(devices: ["speaker"], sampleRate: 48_000)
    private let headphones = AudioOutput(devices: ["bluetooth"], sampleRate: 44_100)

    @Test func lostOutputStops() {
        #expect(PlaybackRules.reaction(outputLost: true, before: headphones, now: speaker, engineRuns: false) == .stop)
        #expect(PlaybackRules.reaction(outputLost: true, before: speaker, now: speaker, engineRuns: true) == .stop)
    }

    @Test func otherChangesRebuild() {
        let faster = AudioOutput(devices: speaker.devices, sampleRate: 96_000)
        for new in [headphones, faster] {
            #expect(PlaybackRules.reaction(outputLost: false, before: speaker, now: new, engineRuns: true) == .rebuild)
        }
        // The system has stopped the engine, even if the output looks the same.
        #expect(PlaybackRules.reaction(outputLost: false, before: speaker, now: speaker, engineRuns: false) == .rebuild)
    }

    @Test func noChangeIsIgnored() {
        #expect(PlaybackRules.reaction(outputLost: false, before: speaker, now: speaker, engineRuns: true) == .ignore)
    }

    @Test func onlyTheDeviceInUseCanBeLost() {
        func isLost(_ removed: Bool, _ before: [String], _ now: [String]) -> Bool {
            PlaybackRules.isOutputLost(deviceRemoved: removed, before: before, now: now)
        }
        #expect(isLost(true, ["bluetooth"], ["speaker"]))
        #expect(isLost(true, [], ["speaker"]))
        #expect(!isLost(true, ["speaker"], ["speaker"]))
        #expect(!isLost(false, ["speaker"], ["bluetooth"]))
    }

    @Test func resumesOnlyWhenAllAgree() {
        func resumes(_ wasPlaying: Bool, _ lost: Bool, _ allowed: Bool) -> Bool {
            PlaybackRules.resumesAfterInterruption(wasPlaying: wasPlaying, outputLost: lost, systemAllows: allowed)
        }
        #expect(resumes(true, false, true))
        #expect(!resumes(false, false, true))
        #expect(!resumes(true, true, true))
        #expect(!resumes(true, false, false))
    }
}
