import AVFAudio
import DrumCore
import Foundation
import Testing
@testable import DrumAudio

/// 120 BPM at 48 kHz: 24_000 frames a beat, 96_000 a 4/4 bar. The master stage halves every level.
@Suite struct RenderBridgeTests {
    private let kickOnOne = Song([Box("A", [Ring(.kick, 16, [0])])])
    private let silent = Song([Box("A", [Ring(.kick, 16, [])])])

    private func bridge(_ song: Song, kit: ResolvedKit = .impulse()) -> RenderBridge {
        RenderBridge(sampleRate: 48_000, song: song, kit: kit)
    }

    @discardableResult
    private func render(_ bridge: RenderBridge, _ total: Int, block: Int = 512, hostTime: Double = 0) -> [Float] {
        var out = [Float](repeating: 99, count: total)
        out.withUnsafeMutableBufferPointer { buffer in
            for start in stride(from: 0, to: total, by: block) {
                bridge.render(frameCount: min(block, total - start), into: buffer.baseAddress! + start,
                              hostTimeSeconds: hostTime + Double(start) / 48_000)
            }
        }
        return out
    }

    // MARK: Commands and position

    @Test func commandStartsPlayback() {
        let bridge = bridge(silent)
        render(bridge, 512)
        #expect(!bridge.position().isPlaying)
        bridge.send(.start)
        render(bridge, 512)
        #expect(bridge.position().isPlaying)
    }

    /// Review Focus 3.
    @Test func restartKeepsCurrentBox() {
        let a = Box("A", [Ring(.kick, 16, [])]), b = Box("B", [Ring(.snare, 16, [])])
        let bridge = bridge(Song([a, b], countIn: 1))
        bridge.send(.start)
        bridge.send(.queue(b.id))
        render(bridge, 96_000 + 50_000)
        #expect(bridge.position().boxID == b.id && !bridge.position().isCountIn)
        bridge.send(.stop)
        render(bridge, 512)
        bridge.send(.start)
        render(bridge, 96_000, block: 500)
        #expect(bridge.position().boxID == b.id && bridge.position().isCountIn)
        render(bridge, 500)
        let position = bridge.position()
        #expect(position.boxID == b.id && !position.isCountIn)
        #expect(position.absoluteBeat == position.barStartBeat)
    }

    @Test func moreCommandsThanTheQueueHoldsKeepTheirOrder() {
        let boxes = (0..<2).map { Box("\($0)", [Ring(.kick, 16, [])]) }
        let bridge = bridge(Song(boxes))
        for _ in 0..<100 {
            bridge.send(.startAt(boxID: boxes[0].id, countIn: false))
            bridge.send(.stop)
        }
        bridge.send(.startAt(boxID: boxes[1].id, countIn: false))
        for _ in 0..<5 {
            render(bridge, 512)
            bridge.drainRetired()
        }
        #expect(bridge.position().isPlaying && bridge.position().boxID == boxes[1].id)
    }

    /// 4/4 → 7/8 at 120 BPM. With 200 ms of latency, box A is heard up to 200 ms into box B.
    @Test func thePreviousBarIsPublished() throws {
        let a = Box("A", [Ring(.kick, 16, [])]), b = Box("B", Meter(7, 8), [Ring(.kick, 7, [])])
        let bridge = bridge(Song([a, b], countIn: 1))
        bridge.send(.start)
        render(bridge, 480, block: 480, hostTime: 10)
        #expect(bridge.position().previousBar == nil)
        render(bridge, 96_000, block: 480, hostTime: 10.01)
        let first = try #require(bridge.position().heard(at: 12, latency: 0.2))
        #expect(first.isCountIn && abs(first.beatInBar - 3.6) < 1e-6)
        #expect(!bridge.position().isCountIn)

        bridge.send(.queue(b.id))
        render(bridge, 96_000, block: 480, hostTime: 12.01)
        #expect(bridge.position().boxID == b.id)
        let heard = try #require(bridge.position().heard(at: 14, latency: 0.2))
        #expect(heard.boxID == a.id && heard.barLength == 4 && !heard.isCountIn)
        #expect(abs(heard.beatInBar - 3.6) < 1e-6)

        // A restart cuts the bar off; nothing ended where the new one begins.
        bridge.send(.start)
        render(bridge, 480)
        #expect(bridge.position().previousBar == nil)
        bridge.send(.stop)
        render(bridge, 480)
        #expect(bridge.position().previousBar == nil && bridge.position().heard(at: 0, latency: 0) == nil)
    }

    @Test(arguments: [PlayMode.jam, .chain]) func selectingChangesOnlyTheBox(mode: PlayMode) {
        let boxes = (0..<3).map { Box("\($0)", [Ring(.kick, 16, [])]) }
        let bridge = bridge(Song(boxes))
        bridge.send(.setMode(mode))
        for _ in 0..<2 {
            bridge.send(.select(boxes[1].id))
            render(bridge, 64)
            let position = bridge.position()
            #expect(position.boxID == boxes[1].id && position.mode == mode && position.queuedBoxID == nil)
            #expect(!position.isPlaying)
        }
        bridge.send(.select(UUID()))
        render(bridge, 64)
        #expect(bridge.position().boxID == boxes[1].id)
        // While playing it is not a way to jump.
        bridge.send(.start)
        render(bridge, 64)
        let playing = bridge.position().boxID
        bridge.send(.select(boxes[2].id))
        render(bridge, 64)
        #expect(bridge.position().isPlaying && bridge.position().boxID == playing)
    }

    // MARK: Songs and kits

    @Test func publishedSongIsUsed() {
        let bridge = bridge(silent)
        bridge.publish(song: kickOnOne)
        bridge.send(.start)
        #expect(render(bridge, 512)[0] == 0.5)
    }

    @Test func publishedKitIsUsed() {
        let bridge = bridge(kickOnOne, kit: ResolvedKit(Kit(id: "", name: "", samples: [:]), fallback: nil,
                                                        sampleRate: 48_000))
        bridge.publish(kit: .impulse())
        bridge.send(.start)
        #expect(render(bridge, 512)[0] == 0.5)
    }

    @Test func lastOfManyPublishedSongsIsHeard() {
        let bridge = bridge(silent)
        for _ in 0..<99 { bridge.publish(song: silent) }
        bridge.publish(song: kickOnOne)
        // Sent after the last song, so it must not overtake it.
        bridge.send(.start)
        var x: [Float] = []
        for _ in 0..<4 {
            x += render(bridge, 512)
            bridge.drainRetired()
        }
        #expect(onsets(x).count == 1)
    }

    /// The previous kit rings for a second. Meanwhile several more are chosen; only the last may be heard after it.
    @Test func lastOfManyPublishedKitsIsHeardNext() {
        let bridge = bridge(Song([Box("A", [Ring(.kick, 4, [0, 1, 2, 3])])]), kit: .constant(0.1, frames: 48_000))
        bridge.send(.start)
        render(bridge, 512)
        bridge.publish(kit: .constant(0.2))
        render(bridge, 512)
        for _ in 0..<20 {
            bridge.publish(kit: .constant(0.3))
            render(bridge, 512)
        }
        for _ in 0..<20 { bridge.publish(kit: .constant(0.3)) }
        bridge.publish(kit: .constant(1))
        for _ in 0..<110 {
            render(bridge, 480)
            bridge.drainRetired()
        }
        // The fourth beat, by when the first kit has fallen silent.
        let rest = render(bridge, 48_000)
        #expect(rest.max() == 0.5)
        #expect(!rest.contains { $0 > 0.14 && $0 < 0.16 })
    }

    @Test func retiredSongsAreReturned() {
        weak var first: AnyObject?
        weak var second: AnyObject?
        func storage(_ song: Song) -> AnyObject { unsafeBitCast(song.boxes, to: AnyObject.self) }
        let bridge: RenderBridge
        do {
            let a = Song([Box("A", [Ring(.kick, 16, [0])])]), b = Song([Box("B", [Ring(.kick, 16, [0])])])
            first = storage(a)
            second = storage(b)
            bridge = self.bridge(silent)
            bridge.publish(song: a)
            bridge.publish(song: b)
        }
        render(bridge, 512)
        #expect(first != nil)
        bridge.drainRetired()
        #expect(first == nil)
        #expect(second != nil)
    }

    /// If the main thread hangs, the audio thread must not take what it could not give back.
    @Test func nothingIsTakenWhileTheRetiredQueuesAreFull() {
        let bridge = bridge(silent, kit: .constant(0.2))
        bridge.publish(song: kickOnOne)
        bridge.publish(kit: .constant(1))
        bridge.send(.start)
        while bridge.retiredSongs.push(silent) {}
        while bridge.retiredKits.push(.impulse()) {}
        #expect(render(bridge, 512).allSatisfy { $0 == 0 })
        #expect(!bridge.position().isPlaying)
        bridge.drainRetired()
        #expect(render(bridge, 512)[0] == 0.5)
    }

    // MARK: MIDI

    @Test func midiEventsCarryHostTime() throws {
        let bridge = bridge(Song([Box("A", [Ring(.kick, 4, [0, 1])])]))
        bridge.send(.start)
        render(bridge, 48_000, hostTime: 10)
        let first = try #require(bridge.midiEvents.pop()), second = try #require(bridge.midiEvents.pop())
        #expect(first.event.voice == .kick)
        #expect(abs(first.hostTimeSeconds - 10) < 1e-9)
        #expect(abs(second.hostTimeSeconds - 10.5) < 1e-9)
        #expect(bridge.midiEvents.pop() == nil)
    }

    @Test func countInClicksAreNotMIDIEvents() {
        var song = kickOnOne
        song.countInBars = 1
        let bridge = bridge(song)
        bridge.send(.start)
        #expect(onsets(render(bridge, 96_000)).count == 4)
        #expect(bridge.midiEvents.pop() == nil)
        render(bridge, 512)
        #expect(bridge.midiEvents.pop()?.event.voice == .kick)
    }

    // MARK: Level

    @Test func outputStaysWithinOneWhateverTheBlockSize() {
        let voices: [VoiceRole] = [.kick, .snare, .clap, .crash, .openHat, .tomLow]
        let song = Song([Box("A", voices.map { Ring($0, 16, Array(0..<16)) })])
        let kit = ResolvedKit(SynthKit.make(sampleRate: 48_000), fallback: nil, sampleRate: 48_000)
        func output(block: Int) -> [Float] {
            let bridge = bridge(song, kit: kit)
            bridge.send(.start)
            return render(bridge, 96_000, block: block)
        }
        let reference = output(block: 64), other = output(block: 4_801)
        #expect(reference.allSatisfy { abs($0) <= 1 })
        #expect(reference.contains { abs($0) > 0.75 })
        #expect(zip(reference, other).allSatisfy { $0 == $1 })
    }

    // MARK: Parking

    @Test func parkCarriesOutWhatWasStillWaiting() {
        let a = Box("A", [Ring(.kick, 4, [0])]), b = Box("B", [Ring(.kick, 4, [0])])
        let bridge = bridge(Song([a]))
        bridge.publish(song: Song([a, b]))
        bridge.send(.startAt(boxID: b.id, countIn: false))
        #expect(bridge.park())
        #expect(bridge.position().isPlaying && bridge.position().boxID == b.id)
        // Nobody heard that hit.
        #expect(bridge.midiEvents.pop() == nil)
        // The audio thread finds nothing to do.
        #expect(render(bridge, 512).allSatisfy { $0 == 0 })
    }

    @Test func parkTakesTheLatestOfManySongs() {
        let bridge = bridge(silent)
        for _ in 0..<50 { bridge.publish(song: silent) }
        let last = Box("Last", [Ring(.kick, 4, [0])])
        bridge.publish(song: Song([last]))
        bridge.park()
        #expect(bridge.position().boxID == last.id)
    }

    /// Nothing is rendered while parked, and still the position follows and the latest of everything is used.
    @Test func parkedBridgeStaysUpToDate() {
        let a = Box("A", [Ring(.kick, 4, [0])]), b = Box("B", [Ring(.kick, 4, [0])])
        let bridge = bridge(Song([a, b]), kit: .constant(0.1))
        bridge.park()
        bridge.send([.setMode(.chain), .startAt(boxID: b.id, countIn: false), .stop])
        #expect(bridge.position().boxID == b.id && bridge.position().mode == .chain && !bridge.position().isPlaying)
        bridge.send(.queue(a.id))
        #expect(bridge.position().queuedBoxID == a.id)

        for number in 1...500 {
            bridge.publish(song: Song([Box("C", [Ring(.kick, 4, number == 500 ? [0, 1] : [0, 1, 2, 3])])]))
            bridge.publish(kit: .constant(number == 500 ? 1 : 0.2))
        }
        #expect(bridge.retiredSongs.count == 0 && bridge.retiredKits.count == 0)
        bridge.unpark()
        bridge.send(.start)
        let x = render(bridge, 96_000)
        #expect(onsets(x) == [0, 24_000])
        #expect(x.max() == 0.5)
        #expect(bridge.midiEvents.pop()?.event.voice == .kick)
    }

    @Test func silentOnlyOnceEveryVoiceHasEnded() {
        let bridge = bridge(kickOnOne, kit: .constant(0.5, frames: 10_000))
        bridge.send(.start)
        render(bridge, 512)
        #expect(!bridge.isSilent)
        bridge.send(.stop)
        render(bridge, 4_096)
        #expect(!bridge.isSilent)
        render(bridge, 8_192)
        #expect(bridge.isSilent)
    }

    // MARK: Source node

    /// Through a real engine, without a device: proves the level and where the hits are.
    @Test func sourceNodePlaysThroughAnEngine() throws {
        let bridge = bridge(Song([Box("A", [Ring(.kick, 4, [0, 1, 2, 3])])]))
        let engine = AVAudioEngine(), node = bridge.makeSourceNode()
        let format = bridge.format
        #expect(format.channelCount == 2)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4_096)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        bridge.send(.start)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4_096))
        var x: [Float] = []
        while x.count < 96_000 {
            #expect(try engine.renderOffline(4_096, to: buffer) == .success)
            let left = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            let right = UnsafeBufferPointer(start: buffer.floatChannelData![1], count: Int(buffer.frameLength))
            #expect(left.elementsEqual(right))
            x += left
        }
        engine.stop()
        #expect(onsets(x).prefix(4) == [0, 24_000, 48_000, 72_000])
        #expect(x.max() == 0.5)
    }
}
