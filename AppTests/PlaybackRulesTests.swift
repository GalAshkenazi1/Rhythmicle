import AVFAudio
import Testing
@testable import DrumCircle

@Suite struct PlaybackRulesTests {
    private let speaker = AudioOutput(devices: ["speaker"], sampleRate: 48_000)
    private let headphones = AudioOutput(devices: ["bluetooth"], sampleRate: 44_100)

    private func reaction(_ now: AudioOutput, _ engine: PlaybackRules.EngineState,
                          isPlaying: Bool) -> PlaybackRules.Reaction {
        PlaybackRules.reaction(before: speaker, now: now, engine: engine, isPlaying: isPlaying)
    }

    @Test func changesRebuildWhilePlaying() {
        let faster = AudioOutput(devices: speaker.devices, sampleRate: 96_000)
        #expect(reaction(headphones, .running, isPlaying: true) == .rebuild)
        #expect(reaction(faster, .running, isPlaying: true) == .rebuild)
        // Even if the output looks the same.
        #expect(reaction(speaker, .stoppedBySystem, isPlaying: true) == .rebuild)
    }

    @Test func changesOnlyDiscardTheEngineWhileStopped() {
        #expect(reaction(headphones, .running, isPlaying: false) == .discard)
        #expect(reaction(headphones, .idle, isPlaying: false) == .discard)
        #expect(reaction(speaker, .stoppedBySystem, isPlaying: false) == .discard)
    }

    @Test func noChangeIsIgnored() {
        #expect(reaction(speaker, .running, isPlaying: true) == .ignore)
        #expect(reaction(speaker, .idle, isPlaying: false) == .ignore)
    }

    @Test func anUnexplainedDeviceNeedsMorePatience() {
        let long = PlaybackRules.patience(deviceChanged: true, isExplained: false)
        #expect(long > .seconds(1))
        #expect(PlaybackRules.patience(deviceChanged: true, isExplained: true) < long)
        #expect(PlaybackRules.patience(deviceChanged: false, isExplained: false) < long)
    }

    @Test func onlyHarmlessReasonsExplainADevice() {
        func explains(_ reason: AVAudioSession.RouteChangeReason?, isBuiltIn: Bool) -> Bool {
            AudioSessionManager.explainsDevice(reason, isBuiltIn: isBuiltIn)
        }
        for isBuiltIn in [true, false] {
            #expect(explains(.override, isBuiltIn: isBuiltIn))
            for reason in [nil, .oldDeviceUnavailable, .routeConfigurationChange, .wakeFromSleep, .unknown,
                           .noSuitableRouteForCategory] as [AVAudioSession.RouteChangeReason?] {
                #expect(!explains(reason, isBuiltIn: isBuiltIn))
            }
        }
        for reason in [.newDeviceAvailable, .categoryChange] as [AVAudioSession.RouteChangeReason] {
            #expect(explains(reason, isBuiltIn: false))
            #expect(!explains(reason, isBuiltIn: true))
        }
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
        func resumes(_ wasPlaying: Bool, _ lost: Bool, _ allowed: Bool, after seconds: Int = 20,
                     stayedInFront: Bool = false) -> Bool {
            PlaybackRules.resumesAfterInterruption(wasPlaying: wasPlaying, outputLost: lost, systemAllows: allowed,
                                                   lasted: .seconds(seconds), stayedInFront: stayedInFront)
        }
        #expect(resumes(true, false, true))
        #expect(!resumes(false, false, true))
        #expect(!resumes(true, true, true))
        #expect(!resumes(true, false, false))
        // Reported late, when the user opens the app again.
        #expect(!resumes(true, false, true, after: 3_600))
        #expect(resumes(true, false, true, after: 3_600, stayedInFront: true))
    }
}
