import DrumCore
import Foundation
import Testing
@testable import DrumAudio

/// 120 BPM at 48 kHz: 24_000 frames a beat, 6_000 a sixteenth, 96_000 a 4/4 bar.
@Suite struct RendererTests {
    func playing(_ song: Song, kit: ResolvedKit = .impulse(), mode: PlayMode = .jam, maxVoices: Int = 64) -> Renderer {
        let renderer = Renderer(sampleRate: 48_000, song: song, kit: kit, maxVoices: maxVoices)
        renderer.handle(.setMode(mode))
        renderer.handle(.start)
        return renderer
    }

    /// `#expect(a == b)` would spend minutes on listing the differences of two long arrays.
    func expectSame<T: Equatable>(_ a: [T], _ b: [T], _ comment: Comment? = nil,
                                  at location: SourceLocation = #_sourceLocation) {
        let difference = a.count == b.count ? a.indices.first { a[$0] != b[$0] } : min(a.count, b.count)
        #expect(difference == nil, comment, sourceLocation: location)
    }

    // MARK: Timing

    @Test func kickOnOneAndThree() {
        let r = playing(Song([Box("A", [Ring(.kick, 16, [0, 8])])]))
        #expect(onsets(renderFrames(r, total: 96_000, block: 512)) == [0, 48_000])
    }

    @Test func blockSizeInvariance() {
        let box = Box("A", feel: Feel(swing: 0.6, humanizeTiming: 1, humanizeVelocity: 1),
                      [Ring(.kick, 16, [0, 3, 8, 10]), Ring(.snare, 16, [4, 12]), Ring(.closedHat, 16, Array(0..<16)),
                       Ring(.openHat, 12, [1, 5, 11])])
        // Real sounds and few voices, so that ringing, choking and stealing have to agree too.
        let kit = ResolvedKit(SynthKit.make(sampleRate: 48_000), fallback: nil, sampleRate: 48_000)
        func render(block: Int) -> [Float] {
            renderFrames(playing(Song([box]), kit: kit, maxVoices: 4), total: 192_000, block: block)
        }
        let reference = render(block: 64)
        #expect(reference.contains { $0 != 0 })
        for block in [1, 256, 333, 4096, 50_000, 192_000] { expectSame(render(block: block), reference, "\(block)") }
    }

    @Test func polyrhythmThreeFour() {
        let r = playing(Song([Box("A", [Ring(.kick, 3, [0, 1, 2]), Ring(.snare, 4, [0, 1, 2, 3])])]))
        let x = renderFrames(r, total: 96_000, block: 256)
        #expect(onsets(x) == [0, 24_000, 32_000, 48_000, 64_000, 72_000])
        #expect(x[0] == 2)
    }

    @Test func queuedBoxStartsOnBarLine() {
        let a = Box("A", [Ring(.kick, 16, [])]), b = Box("B", Meter(7, 8), [Ring(.kick, 7, [0])])
        let r = playing(Song([a, b]))
        var x = renderFrames(r, total: 50_000, block: 512)
        r.handle(.queue(b.id))
        x += renderFrames(r, total: 200_000, block: 512)
        #expect(onsets(x) == [96_000, 96_000 + 84_000])
    }

    @Test func tempoChangesAtBarLine() {
        let a = Box("A", [Ring(.kick, 16, [0])]), b = Box("B", bpm: 60, [Ring(.kick, 16, [8])])
        let r = playing(Song([a, b]))
        var x = renderFrames(r, total: 1_000, block: 512)
        r.handle(.queue(b.id))
        x += renderFrames(r, total: 250_000, block: 512)
        #expect(onsets(x) == [0, 96_000 + 96_000])
    }

    @Test func songTempoChangedMidBarWaitsForTheBarLine() {
        var song = Song([Box("A", [Ring(.kick, 4, [0, 1, 2, 3])])])
        let r = playing(song)
        var x = renderFrames(r, total: 30_000, block: 512)
        song.bpm = 240
        r.replaceSong(song)
        x += renderFrames(r, total: 100_000, block: 512)
        #expect(onsets(x) == [0, 24_000, 48_000, 72_000, 96_000, 108_000, 120_000])
    }

    @Test func velocityHalfGivesQuarterGain() {
        let r = playing(Song([Box("A", [Ring(.kick, 16, [0], velocity: 0.5)])]))
        #expect(renderFrames(r, total: 64, block: 64)[0] == 0.25)
    }

    @Test func countInThenFirstBar() {
        let r = playing(Song([Box("A", [Ring(.kick, 16, [0])])], countIn: 1))
        var x: [Float] = [], wasCountIn: [Bool] = []
        for _ in 0..<200 {
            x += renderFrames(r, total: 960, block: 960)
            wasCountIn.append(r.position.isCountIn)
        }
        #expect(onsets(x) == [0, 24_000, 48_000, 72_000, 96_000])
        #expect(wasCountIn == (0..<200).map { $0 < 100 })
    }

    @Test func extremeTempoEmitsEveryHitOnce() {
        let song = Song([Box("A", Meter(15, 16), [Ring(.kick, 32, Array(0..<32))])], bpm: 300)
        let frames = [17, 256, 4096].map { block in
            startedEvents(playing(song), total: 4 * 36_000, block: block).map(\.frame)
        }
        #expect(frames.map(\.count) == [128, 128, 128])
        #expect(frames[0] == frames[1] && frames[1] == frames[2])
        #expect(Set(frames[0]).count == 128)
    }

    /// The events and frames of each bar, worked out in one go instead of block by block.
    func expectedEvents(_ song: Song, bars: Int, sampleRate: Double = 48_000) -> (events: [StartedEvent], end: Int64) {
        var transport = Transport(song: song)
        var expected: [StartedEvent] = [], start: Int64 = 0
        for _ in 0..<bars {
            let plan = transport.nextBar()
            let framesPerBeat = sampleRate * 60 / plan.bpm
            let end = start + Int64((plan.lengthBeats * framesPerBeat).rounded())
            var events = ContiguousArray<ScheduledEvent>()
            Scheduler.events(for: plan, in: plan.startBeat..<plan.endBeat, song: song, into: &events)
            expected += events.map {
                let frame = start + Int64((($0.beat - plan.startBeat) * framesPerBeat).rounded())
                return StartedEvent(frame: min(frame, end - 1), event: $0)
            }
            start = end
        }
        return (expected, start)
    }

    @Test(arguments: [(97.0, 256, 0.6), (120, 333, 0.6), (174, 256, 0.6), (300, 17, 0.6), (300, 64, 0.75)])
    func swungAndHumanizedHitsAreNeverLost(bpm: Double, block: Int, swing: Double) {
        let song = Song([Box("A", feel: Feel(swing: swing, humanizeTiming: 1, humanizeVelocity: 1),
                             [Ring(.kick, 16, Array(0..<16)), Ring(.snare, 32, Array(0..<32)),
                              Ring(.closedHat, 7, Array(0..<7))])], bpm: bpm)
        let expected = expectedEvents(song, bars: 100)
        #expect(expected.events.count == 5_500)
        expectSame(startedEvents(playing(song), total: Int(expected.end), block: block), expected.events)
    }

    @Test func oddSampleRatesAndLongPlayingDoNotDrift() {
        // 50.5 BPM at 44.1 kHz: no beat is a whole number of frames. Each bar is off by less than one, and that is all.
        let song = Song([Box("A", Meter(7, 8), [Ring(.kick, 5, [0, 1, 2, 3, 4])])], bpm: 50.5)
        let expected = expectedEvents(song, bars: 200, sampleRate: 44_100)
        let r = Renderer(sampleRate: 44_100, song: song, kit: .impulse(sampleRate: 44_100))
        r.handle(.start)
        expectSame(startedEvents(r, total: Int(expected.end), block: 4096), expected.events)
        #expect(abs(Double(expected.end) - 200 * 3.5 * 44_100 * 60 / 50.5) <= 100)
    }

    // MARK: Starting, stopping, modes

    @Test func silentUntilStarted() {
        let r = Renderer(sampleRate: 48_000, song: Song([Box("A", [Ring(.kick, 16, [0])])]), kit: .impulse())
        #expect(onsets(renderFrames(r, total: 1_000, block: 100)).isEmpty)
        #expect(!r.position.isPlaying)
        r.handle(.start)
        // The bar starts with the block that follows, not on frame 0 of the renderer.
        #expect(onsets(renderFrames(r, total: 1_000, block: 100)) == [0])
        #expect(r.framesRendered == 2_000)
    }

    @Test func stopLetsVoicesRingButSchedulesNothing() {
        let r = playing(Song([Box("A", [Ring(.kick, 16, [0, 1, 2])])]), kit: .long(.kick, 0.5, seconds: 0.1))
        var x = renderFrames(r, total: 1_000, block: 256)
        r.handle(.stop)
        #expect(!r.position.isPlaying)
        x += renderFrames(r, total: 20_000, block: 256)
        #expect(onsets(x) == Array(0..<4_800))
        #expect(x[4_799] == 0.5)
    }

    @Test func startWhilePlayingBeginsTheBarAgain() {
        let r = playing(Song([Box("A", [Ring(.kick, 16, [0, 8])])]))
        var x = renderFrames(r, total: 10_000, block: 256)
        r.handle(.start)
        x += renderFrames(r, total: 90_000, block: 256)
        #expect(onsets(x) == [0, 10_000, 58_000])
    }

    @Test func startWhilePlayingForgetsTheQueuedBox() {
        let a = Box("A", [Ring(.kick, 2, [0])]), b = Box("B", [Ring(.snare, 2, [0])])
        let r = playing(Song([a, b]))
        _ = renderFrames(r, total: 1_000, block: 500)
        r.handle(.queue(b.id))
        r.handle(.start)
        #expect(voices(r, bars: 2) == [.kick, .kick])
        #expect(r.position.boxID == a.id && r.position.queuedBoxID == nil)
    }

    @Test func stopResetsTheTrainerAndKeepsTheBox() {
        let boxes = [Box("A", [Ring(.kick, 1, [0])]), Box("B", [Ring(.snare, 2, [0])])]
        let r = playing(Song(boxes, trainer: TempoTrainer(isOn: true, stepBPM: 10, everyLoops: 1, targetBPM: 200)))
        r.handle(.queue(boxes[1].id))
        _ = renderFrames(r, total: 400_000, block: 512)
        #expect(r.position.bpm > 120 && r.position.boxID == boxes[1].id)
        r.handle(.queue(boxes[0].id))
        r.handle(.stop)
        _ = renderFrames(r, total: 512, block: 512)
        #expect(!r.position.isPlaying && r.position.boxID == boxes[1].id)
        #expect(r.position.queuedBoxID == nil)
        r.handle(.start)
        _ = renderFrames(r, total: 512, block: 512)
        #expect(r.position.isPlaying && r.position.boxID == boxes[1].id && r.position.bpm == 120)
        #expect(r.position.absoluteBeat == 0)
    }

    /// Voices of the events of the next bars, for songs whose boxes have one hit each.
    func voices(_ r: Renderer, bars: Int) -> [VoiceRole] {
        startedEvents(r, total: bars * 96_000, block: 4096).map(\.event.voice)
    }

    @Test func chainStartsAtItsTop() {
        let a = Box("A", [Ring(.kick, 2, [0])]), b = Box("B", [Ring(.snare, 2, [0])])
        var song = Song([a, b])
        song.chain = [ChainEntry(boxID: b.id, repeats: 1), ChainEntry(boxID: a.id, repeats: 1)]
        let r = playing(song, mode: .chain)
        #expect(voices(r, bars: 4) == [.snare, .kick, .snare, .kick])
        r.handle(.stop)
        r.handle(.start)
        #expect(voices(r, bars: 2) == [.snare, .kick])
    }

    @Test func startAtSkipsCountInWhenAsked() {
        let a = Box("A", [Ring(.kick, 2, [0])]), b = Box("B", [Ring(.snare, 2, [0])])
        for mode in [PlayMode.jam, .chain] {
            let r = Renderer(sampleRate: 48_000, song: Song([a, b], countIn: 1), kit: .impulse())
            r.handle(.setMode(mode))
            r.handle(.startAt(boxID: b.id, countIn: false))
            #expect(voices(r, bars: 2) == [.snare, mode == .jam ? .snare : .kick])
            r.handle(.startAt(boxID: b.id, countIn: true))
            #expect(voices(r, bars: 2) == [.click, .click, .click, .click, .snare])
        }
    }

    @Test func commandsWhileStoppedOnlyPrepareTheNextStart() {
        let a = Box("A", [Ring(.kick, 2, [0])]), b = Box("B", [Ring(.snare, 2, [0])])
        let r = Renderer(sampleRate: 48_000, song: Song([a, b]), kit: .impulse())
        r.handle(.stop)
        r.handle(.setMode(.chain))
        r.handle(.queue(UUID()))
        r.handle(.queue(b.id))
        #expect(onsets(renderFrames(r, total: 100_000, block: 512)).isEmpty)
        #expect(!r.position.isPlaying && r.position.mode == .jam && r.position.queuedBoxID == b.id)
        r.handle(.start)
        #expect(voices(r, bars: 2) == [.snare, .snare])
    }

    // MARK: Editing while playing

    @Test func replaceSongMidBarIsHeardSameBar() {
        var song = Song([Box("A", [Ring(.snare, 16, [])])])
        let r = playing(song)
        var x = renderFrames(r, total: 50_000, block: 512)
        song.boxes[0].rings[0].toggle(step: 12)
        r.replaceSong(song)
        x += renderFrames(r, total: 46_000, block: 512)
        #expect(onsets(x) == [72_000])
    }

    @Test func playedHitsDoNotPlayAgainWhenAnEditMovesThemLater() {
        var song = Song([Box("A", [Ring(.snare, 2, []), Ring(.kick, 8, [1, 3, 5])])])
        let r = playing(song)
        var x = renderFrames(r, total: 12_500, block: 500)      // step 1 played at 12_000
        song.boxes[0].feel.swing = 0.75                         // and would now be at 18_000
        song.boxes[0].rings.swapAt(0, 1)
        r.replaceSong(song)
        x += renderFrames(r, total: 2_500, block: 500)
        song.boxes[0].rings[0].setStepCount(16)                 // step 1 is step 2 now, and its offset
        song.boxes[0].rings[0].upsert(Hit(step: 2, offset: 0.49999)) // puts it at 15_000: right now
        r.replaceSong(song)
        x += renderFrames(r, total: 81_000, block: 500)
        #expect(onsets(x) == [12_000, 36_000, 60_000])
        // From the next bar on it is a normal hit again.
        #expect(onsets(renderFrames(r, total: 30_000, block: 500)) == [15_000])
    }

    @Test func aPlayedHitMergedWithAnUnplayedOneStillPlays() {
        var song = Song([Box("A", [Ring(.kick, 16, [5, 6])])])
        let r = playing(song)
        var x = renderFrames(r, total: 31_000, block: 500)      // step 5 played at 30_000, step 6 is due at 36_000
        song.boxes[0].rings[0].setStepCount(8)                  // both are step 3 now, at 36_000
        #expect(song.boxes[0].rings[0].hits.map(\.step) == [3])
        r.replaceSong(song)
        x += renderFrames(r, total: 65_000, block: 500)
        #expect(onsets(x) == [30_000, 36_000])
    }

    @Test func playedHitsAreRememberedWhileTheirBoxIsDeleted() {
        let a = Box("A", [Ring(.snare, 8, []), Ring(.kick, 8, [1, 3])]), b = Box("B", [Ring(.snare, 8, [])])
        var song = Song([a, b])
        let r = playing(song)
        var x = renderFrames(r, total: 10_000, block: 500)
        song.boxes = [b]
        r.replaceSong(song)
        x += renderFrames(r, total: 2_500, block: 500)          // step 1 plays at 12_000, from the old song
        song.boxes = [a, b]
        song.boxes[0].rings.swapAt(0, 1)
        song.boxes[0].feel.swing = 0.75                         // moves it to 18_000, and step 3 to 42_000
        r.replaceSong(song)
        x += renderFrames(r, total: 83_500, block: 500)
        #expect(onsets(x) == [12_000, 42_000])
    }

    @Test func ringsThatShareAnIDKeepTheirOwnHits() {
        let kick = Ring(.kick, 8, [1])
        let twin = Ring(id: kick.id, voice: .snare, stepCount: 4, hits: [Hit(step: 1)])
        var song = Song([Box("A", [kick, twin])])
        let r = playing(song)
        var x = renderFrames(r, total: 13_000, block: 500)      // the kick played at 12_000
        song.boxes[0].feel.swing = 0.75                         // moves the kick to 18_000 and the snare to 36_000
        r.replaceSong(song)
        x += renderFrames(r, total: 83_000, block: 500)
        #expect(onsets(x) == [12_000, 36_000])
    }

    @Test func hitsMovedBeforeNowAreNotPlayedLate() {
        var song = Song([Box("A", [Ring(.kick, 16, [8])])])
        let r = playing(song)
        var x = renderFrames(r, total: 30_000, block: 512)
        song.boxes[0].rings[0] = Ring(.kick, 16, [4, 12])
        r.replaceSong(song)
        x += renderFrames(r, total: 66_000, block: 512)
        #expect(onsets(x) == [72_000])
    }

    @Test func deletedPlayingBoxFinishesItsBar() {
        let a = Box("A", [Ring(.snare, 4, [1])]), b = Box("B", [Ring(.kick, 4, [0, 1, 2, 3])])
        var song = Song([a, b])
        let r = Renderer(sampleRate: 48_000, song: song, kit: .impulse())
        r.handle(.startAt(boxID: b.id, countIn: false))
        var x = renderFrames(r, total: 30_000, block: 512)
        song.boxes.removeLast()
        r.replaceSong(song)
        song.name = "Edited once more"
        r.replaceSong(song)
        x += renderFrames(r, total: 162_000, block: 512)
        #expect(onsets(x) == [0, 24_000, 48_000, 72_000, 96_000 + 24_000])
        #expect(r.position.boxID == a.id)
    }

    // MARK: Voices

    @Test func chokeSilencesOpenHat() {
        for choker in [VoiceRole.closedHat, .pedalHat] {
            let r = playing(Song([Box("A", [Ring(.openHat, 16, [0]), Ring(choker, 16, [2])])]),
                            kit: .long(.openHat, 0.5, seconds: 1))
            let x = renderFrames(r, total: 48_000, block: 512)
            #expect(x[0..<12_000].allSatisfy { $0 == 0.5 })
            #expect(x[12_000] == 1.5)
            #expect(onsets(x).last == 12_239)
            // A straight line down, without a step that would click.
            let fade = x[12_001..<12_241]
            #expect(zip(fade, fade.dropFirst()).allSatisfy { $0 > $1 && $0 - $1 < 0.5 / 200 })
        }
    }

    @Test func chokeTakesFiveMillisecondsAtAnyRate() {
        for (rate, frames) in [(44_100.0, 221), (96_000, 480)] {
            let song = Song([Box("A", [Ring(.openHat, 16, [0]), Ring(.closedHat, 16, [2])])])
            let r = Renderer(sampleRate: rate, song: song,
                             kit: .long(.openHat, 0.5, seconds: 1, sampleRate: rate))
            r.handle(.start)
            #expect(onsets(renderFrames(r, total: Int(rate), block: 512)).last == Int(rate / 4) + frames - 1)
        }
    }

    @Test func otherVoicesAreNotChoked() {
        let r = playing(Song([Box("A", [Ring(.ride, 16, [0]), Ring(.closedHat, 16, [2]), Ring(.kick, 16, [3])])]),
                        kit: .long(.ride, 0.5, seconds: 1))
        #expect(onsets(renderFrames(r, total: 90_000, block: 512)) == Array(0..<48_000))
    }

    @Test func aSecondChokeDoesNotProlongTheFade() {
        // The pedal comes 120 frames after the closed hat, in the middle of the fade.
        let pedal = Ring(voice: .pedalHat, stepCount: 16, hits: [Hit(step: 2, offset: 0.02)])
        let r = playing(Song([Box("A", [Ring(.openHat, 16, [0]), Ring(.closedHat, 16, [2]), pedal])]),
                        kit: .long(.openHat, 0.5, seconds: 1))
        let x = renderFrames(r, total: 48_000, block: 512)
        #expect(x[12_120] > 1 && onsets(x).last == 12_239)
    }

    @Test func aHitWithoutASampleTakesNoVoice() {
        let ride = SampleBuffer(frames: Array(repeating: 0.5, count: 48_000), sampleRate: 48_000)
        let empty = SampleBuffer(frames: [], sampleRate: 48_000)
        for samples in [[VoiceRole.ride: ride], [.ride: ride, .kick: empty]] {
            let kit = ResolvedKit(Kit(id: "gaps", name: "Gaps", samples: samples), fallback: nil, sampleRate: 48_000)
            let r = playing(Song([Box("A", [Ring(.ride, 16, [0]), Ring(.kick, 16, [2])])]), kit: kit, maxVoices: 1)
            #expect(renderFrames(r, total: 48_000, block: 512).allSatisfy { $0 == 0.5 })
        }
    }

    @Test func aStolenVoiceFadesInsteadOfClicking() {
        // The kick that takes the only voice is far too quiet to hide a click.
        let box = Box("A", [Ring(.ride, 16, [0]), Ring(.kick, 16, [1], velocity: 0.05)])
        let r = playing(Song([box]), kit: .long(.ride, 1, seconds: 1), maxVoices: 1)
        let x = renderFrames(r, total: 48_000, block: 512)
        let jumps = zip(x, x.dropFirst()).map { abs($1 - $0) }
        #expect(jumps.max()! < 0.01)
        #expect(x[5_999] == 1 && x[6_000] == 1.0025)            // the kick is on time, on top of the fading ride
        #expect(onsets(x).last == 6_239)
    }

    @Test func thePoolNeverHoldsMoreThanItsFixedNumberOfVoices() {
        var pool = VoicePool(capacity: 3, fadeLength: 240)
        let kit = ResolvedKit.constant(0.5, frames: 1_000)
        for _ in 0..<1_000 { pool.start(.kick, gain: 1) }
        #expect(pool.count == 3 + VoicePool.fadingVoices)
        var out = [Float](repeating: 0, count: 240)
        pool.mix(frames: 240, into: &out, kit: kit, previousKit: nil)
        #expect(pool.count == 3)
        #expect(out[0] == 0.5 * Float(3 + VoicePool.fadingVoices))
    }

    @Test func aFullPoolReplacesTheOldestVoice() {
        // Three long sounds of different loudness in a pool of two.
        let velocities = [1.0, 0.5, 0.25]
        let ring = Ring(voice: .ride, stepCount: 16, hits: velocities.enumerated().map { Hit(step: $0, velocity: $1) })
        let r = playing(Song([Box("A", [ring])]), kit: .long(.ride, 1, seconds: 1), maxVoices: 2)
        let x = renderFrames(r, total: 96_000, block: 512)
        // The first one is still at full strength on frame 12_000, and gone 240 frames later.
        #expect([0, 6_000, 12_000, 12_120, 12_240, 53_999, 54_000, 59_999, 60_000].map { x[$0] }
            == [1, 1.25, 1.3125, 0.8125, 0.3125, 0.3125, 0.0625, 0.0625, 0])
    }

    // MARK: Kits

    @Test func kitChangeKeepsSoundingVoices() {
        let r = playing(Song([Box("A", [Ring(.kick, 4, [0, 1])])]), kit: .constant(0.25, frames: 30_000))
        var x = renderFrames(r, total: 1_000, block: 500)
        r.replaceKit(.constant(0.5, frames: 10))
        #expect(!r.canReplaceKit)
        x += renderFrames(r, total: 47_000, block: 500)
        #expect(x[0..<24_000].allSatisfy { $0 == 0.25 })
        #expect(x[24_000..<24_010].allSatisfy { $0 == 0.75 })
        #expect(x[24_010..<30_000].allSatisfy { $0 == 0.25 })
        #expect(x[30_000...].allSatisfy { $0 == 0 })
        #expect(r.canReplaceKit)
    }

    @Test func aKitReplacedTooEarlyWaitsForTheFirstOneToFallSilent() {
        let r = playing(Song([Box("A", [Ring(.kick, 4, [0, 1, 2, 3])])]), kit: .constant(0.125, frames: 30_000))
        var retired: [Float] = []
        r.retireKit = { retired.append($0.sample(for: .kick)!.frames[0]) }
        _ = renderFrames(r, total: 1_000, block: 500)
        r.replaceKit(.constant(0.25, frames: 10_000))           // sounds at 24_000
        var x = renderFrames(r, total: 24_000, block: 500)
        #expect(!r.canReplaceKit && retired.isEmpty)
        r.replaceKit(.constant(0.5))                            // would need a third kit: waits
        r.replaceKit(.constant(1))                              // and loses its place to the latest
        #expect(retired == [0.5])
        x += renderFrames(r, total: 71_000, block: 500)
        // `x` begins at frame 1_000.
        #expect([22_999, 23_000, 28_999, 29_000, 32_999, 33_000, 47_000].map { x[$0] }
            == [0.125, 0.375, 0.375, 0.25, 0.25, 0, 1])
        #expect(retired == [0.5, 0.125, 0.25])
        #expect(r.canReplaceKit)
    }

    @Test func aWaitingKitTakesOverAtTheSameHitInAnyBlockSize() {
        func render(block: Int) -> [Float] {
            let r = playing(Song([Box("A", [Ring(.kick, 16, Array(0..<16))])]), kit: .constant(0.125, frames: 10_000))
            var x = renderFrames(r, total: 1_000, block: block)
            r.replaceKit(.constant(0.25, frames: 10_000))
            x += renderFrames(r, total: 6_000, block: block)
            r.replaceKit(.constant(0.5, frames: 10))            // waits until frame 10_000, for the hit on 12_000
            return x + renderFrames(r, total: 40_000, block: block)
        }
        let reference = render(block: 1)
        #expect(reference[12_000] == 0.25 + 0.5)
        for block in [64, 4096, 40_000] { expectSame(render(block: block), reference, "\(block)") }
    }

    @Test func aKitAtAnotherSampleRateIsRefused() {
        let r = playing(Song([Box("A", [Ring(.kick, 4, [0])])]))
        var retired = 0
        r.retireKit = { _ in retired += 1 }
        r.replaceKit(.constant(0.5, sampleRate: 44_100))
        #expect(retired == 1 && r.canReplaceKit)
        #expect(renderFrames(r, total: 10, block: 10)[0] == 1)
    }

    @Test func missingAndEmptySamplesAreSilentButStillReported() {
        let empty = Kit(id: "empty", name: "Empty", samples: [.kick: SampleBuffer(frames: [], sampleRate: 48_000)])
        let r = playing(Song([Box("A", [Ring(.kick, 4, [0]), Ring(.snare, 4, [1])])]),
                        kit: ResolvedKit(empty, fallback: nil, sampleRate: 48_000))
        #expect(startedEvents(r, total: 96_000, block: 512).map(\.frame) == [0, 24_000])
    }

    // MARK: Retiring

    @Test func replacedSongsAndKitsAreRetiredOnce() {
        let a = Box("A", [Ring(.kick, 4, [0])]), b = Box("B", [Ring(.snare, 4, [0])])
        func song(_ name: String, _ boxes: [Box]) -> Song {
            var song = Song(boxes)
            song.name = name
            return song
        }
        let r = playing(song("1", [a, b]), kit: .constant(0.125, frames: 5_000))
        var songs: [String] = [], kits: [Float] = []
        r.retireSong = { songs.append($0.name) }
        r.retireKit = { kits.append($0.sample(for: .kick)!.frames[0]) }
        _ = renderFrames(r, total: 1_000, block: 500)

        r.replaceSong(song("2", [a, b]))
        #expect(songs == ["1"])
        r.replaceSong(song("3", [b]))                           // "2" holds the rest of the bar
        #expect(songs == ["1"])
        r.replaceSong(song("4", [b]))                           // "3" was never needed
        #expect(songs == ["1", "3"])
        r.replaceKit(.constant(0.25))
        #expect(kits.isEmpty)
        _ = renderFrames(r, total: 95_500, block: 500)
        #expect(songs == ["1", "3", "2"])
        #expect(kits == [0.125])

        r.replaceSong(song("5", [a]))
        r.replaceSong(song("6", [a, b]))                        // the deletion undone
        #expect(songs == ["1", "3", "2", "4", "5"])
        r.replaceSong(song("7", [a]))
        r.handle(.stop)
        #expect(songs == ["1", "3", "2", "4", "5", "6"])
        r.replaceSong(song("8", [b]))
        r.replaceKit(.constant(0.5))
        _ = renderFrames(r, total: 200_000, block: 500)
        #expect(songs == ["1", "3", "2", "4", "5", "6", "7"])
        #expect(kits == [0.125, 0.25])
    }

    @Test func aRetiredSongIsTheLastReference() {
        // Changing an array in place is possible only when nobody else holds it.
        func isUnique(_ song: consuming Song) -> Bool {
            let before = song.boxes.withUnsafeBufferPointer { $0.baseAddress }
            song.boxes[0].name = "Changed"
            return song.boxes.withUnsafeBufferPointer { $0.baseAddress } == before
        }
        func fresh() -> Song { Song([Box("A", [Ring(.kick, 4, [0])])]) }
        let check = isUnique(fresh())
        #expect(check)
        let r = Renderer(sampleRate: 48_000, song: fresh(), kit: .impulse())
        var unique: [Bool] = []
        r.retireSong = { (song: consuming Song) in unique.append(isUnique(song)) }
        r.replaceSong(fresh())                                  // while stopped
        r.handle(.start)
        _ = renderFrames(r, total: 1_000, block: 500)
        r.replaceSong(fresh())                                  // its box is gone, so it waits for the bar line
        #expect(unique == [true])
        _ = renderFrames(r, total: 96_000, block: 500)
        #expect(unique == [true, true])
        r.replaceSong(fresh())
        r.handle(.start)
        #expect(unique == [true, true, true])
    }

    // MARK: Position and events

    @Test func positionDescribesTheFirstFrameOfTheBlock() {
        let a = Box("A", [Ring(.kick, 4, [0])]), b = Box("B", Meter(7, 8), bpm: 60, [Ring(.snare, 4, [0])])
        var song = Song([a, b])
        song.chain[0].repeats = 2
        let r = playing(song, mode: .chain)
        var scratch = [Float](repeating: 0, count: 96_000)
        r.render(frameCount: 36_000, into: &scratch, hostTimeSeconds: 10)
        #expect(r.position == PlaybackPosition(
            isPlaying: true, absoluteBeat: 0, barStartBeat: 0, barLengthBeats: 4, bpm: 120, boxID: a.id,
            queuedBoxID: nil, isCountIn: false, hostTimeSeconds: 10, mode: .chain, chainEntryID: song.chain[0].id,
            repeatIndex: 0, repeatCount: 2))
        r.render(frameCount: 60_000, into: &scratch, hostTimeSeconds: 10.75)
        #expect(r.position.absoluteBeat == 1.5 && r.position.hostTimeSeconds == 10.75)
        // This block starts exactly on the bar line, which belongs to the new bar.
        r.render(frameCount: 96_000, into: &scratch)
        #expect(r.position.absoluteBeat == 4 && r.position.barStartBeat == 4 && r.position.repeatIndex == 1)
        r.render(frameCount: 24_000, into: &scratch)
        #expect(r.position == PlaybackPosition(
            isPlaying: true, absoluteBeat: 8, barStartBeat: 8, barLengthBeats: 3.5, bpm: 60, boxID: b.id,
            queuedBoxID: nil, isCountIn: false, hostTimeSeconds: 0, mode: .chain, chainEntryID: song.chain[1].id,
            repeatIndex: 0, repeatCount: 1,
            previousBar: PlayedBar(boxID: a.id, startBeat: 4, lengthBeats: 4, bpm: 120, isCountIn: false)))
        r.handle(.queue(a.id))
        r.render(frameCount: 1, into: &scratch)
        #expect(r.position.absoluteBeat == 8.5 && r.position.mode == .jam && r.position.queuedBoxID == a.id)
    }

    @Test func positionSaysWhatTheTrainerHasAdded() {
        var song = Song([Box("A", [Ring(.kick, 4, [0])])])
        song.tempoTrainer = TempoTrainer(isOn: true, stepBPM: 5, everyLoops: 1, targetBPM: 130)
        let r = playing(song)
        _ = renderFrames(r, total: 96_000 + 1, block: 480)
        #expect(r.position.trainerIncrease == 5 && r.position.bpm == 125)
        #expect(r.position.previousBar?.trainerIncrease == 0)
        _ = renderFrames(r, total: 96_000, block: 480)
        #expect(r.position.trainerIncrease == 10 && r.position.previousBar?.trainerIncrease == 5)
    }

    @Test func eventsAreReportedInFrameOrder() {
        let song = Song([Box("A", Meter(2, 16), feel: Feel(swing: 0.7, humanizeTiming: 1, humanizeVelocity: 1),
                             [Ring(.kick, 16, Array(0..<16)), Ring(.snare, 5, Array(0..<5))])], bpm: 300, countIn: 2)
        let r = playing(song)
        var offsets: [Int] = [], clicks = 0
        r.eventSink = { event, offset in
            offsets.append(offset)
            if event.ringIndex == ScheduledEvent.countInRingIndex { clicks += 1 }
        }
        _ = renderFrames(r, total: 40_000, block: 40_000)       // eight bars and a bit, two of them count-in
        #expect(clicks == 4)
        #expect(offsets.count >= 4 + 6 * 21)
        #expect(zip(offsets, offsets.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(offsets.allSatisfy { (0..<40_000).contains($0) })
    }

    // MARK: Robustness

    @Test func oddBlockSizesAreHarmless() {
        let r = Renderer(sampleRate: 48_000, song: Song([Box("A", [Ring(.kick, 4, [0, 1])])]), kit: .impulse(),
                         maxFramesPerBlock: 0)
        r.handle(.start)
        var scratch: [Float] = [7]
        r.render(frameCount: 0, into: &scratch)
        r.render(frameCount: -5, into: &scratch)
        #expect(scratch == [7] && r.framesRendered == 0)
        #expect(onsets(renderFrames(r, total: 48_000, block: 48_000)) == [0, 24_000])
    }

    @Test func blocksLongerThanTheMaximumAreSplit() {
        let box = Box("A", feel: Feel(swing: 0.6, humanizeTiming: 1),
                      [Ring(.kick, 16, Array(0..<16)), Ring(.snare, 5, [0, 3])])
        func render(maximum: Int) -> (sound: [Float], events: [StartedEvent]) {
            func renderer() -> Renderer {
                let r = Renderer(sampleRate: 48_000, song: Song([box]), kit: .constant(0.5, frames: 700),
                                 maxFramesPerBlock: maximum)
                r.handle(.start)
                return r
            }
            return (renderFrames(renderer(), total: 200_000, block: 50_000),
                    startedEvents(renderer(), total: 200_000, block: 50_000))
        }
        let whole = render(maximum: 50_000)
        #expect(whole.events.count > 36)
        for maximum in [100, 4_097] {
            let split = render(maximum: maximum)
            expectSame(split.sound, whole.sound)
            expectSame(split.events, whole.events)
        }
    }

    @Test(.timeLimit(.minutes(1))) func brokenSongsNeitherTrapNorHang() {
        let everyStep = Ring(.kick, 32, Array(0..<32))
        let numbers = [Double.nan, .infinity, -.infinity, 0, -1, 1e300]
        var songs = [Song([])]
        songs += [Meter(0, 4), Meter(4, 0), Meter(-3, 4), Meter(Int.max, Int.min), Meter(1_000_000, 3)]
            .map { Song([Box("A", $0, [everyStep])]) }
        songs += numbers.map { Song([Box("A", [everyStep])], bpm: $0) }
        songs += numbers.map { Song([Box("A", bpm: $0, [everyStep])]) }
        songs += numbers.flatMap {
            [Feel(swing: $0), Feel(humanizeTiming: $0), Feel(humanizeVelocity: $0)]
                .map { Song([Box("A", feel: $0, [everyStep])]) }
        }
        songs += numbers.map {
            Song([Box("A", [everyStep])], countIn: .max,
                 trainer: TempoTrainer(isOn: true, stepBPM: $0, everyLoops: .min, targetBPM: $0))
        }
        songs.append(Song([Box("A", [])]))

        // At one frame a second a whole bar is one frame long.
        for rate in [1.0, 48_000] {
            if rate > 1 { songs.append(Song([Box("A", Array(repeating: everyStep, count: 100))])) }
            let r = Renderer(sampleRate: rate, song: songs[0], kit: .impulse(sampleRate: rate), maxVoices: 0)
            for mode in [PlayMode.jam, .chain] {
                for song in songs + songs.reversed() {
                    r.handle(.setMode(mode))
                    r.handle(.start)
                    #expect(renderFrames(r, total: 2_000, block: 777).allSatisfy { $0.isFinite })
                    r.replaceSong(song)
                    #expect(renderFrames(r, total: 2_000, block: 777).allSatisfy { $0.isFinite })
                    r.handle(.startAt(boxID: UUID(), countIn: true))
                    #expect(renderFrames(r, total: 2_000, block: 777).allSatisfy { $0.isFinite })
                }
            }
        }
    }

    /// The same commands and edits at the same frames, whatever the blocks between them.
    @Test(arguments: 0..<6) func aWholeSessionSoundsTheSameInAnyBlockSize(seed: Int) {
        func session(block: Int) -> [Float] {
            var random = SeededRandom(seed: UInt64(seed))
            var song = Song([VoiceRole.kick, .openHat, .ride].map { voice in
                Box("\(voice)", Meter(Int.random(in: 1...7, using: &random), 8),
                    feel: Feel(swing: 0.6, humanizeTiming: 1, humanizeVelocity: 1),
                    [Ring(voice, 16, Array(0..<16)), Ring(.closedHat, 5, [0, 2, 3]), Ring(.snare, 7, [1, 4, 6])])
            }, bpm: 170, countIn: 1)
            let all = song.boxes
            let r = playing(song, kit: .constant(0.3, frames: 9_001), maxVoices: 6)
            var out: [Float] = []
            for _ in 0..<60 {
                let box = all.randomElement(using: &random)!
                switch Int.random(in: 0..<12, using: &random) {
                case 10, 11: r.replaceKit(.constant(Float.random(in: 0.1...0.5, using: &random), frames: 9_001))
                case 0: r.handle(.start)
                case 1: r.handle(.startAt(boxID: box.id, countIn: Bool.random(using: &random)))
                case 2: r.handle(.stop)
                case 3: r.handle(.setMode(Bool.random(using: &random) ? .jam : .chain))
                case 4, 5: r.handle(.queue(box.id))
                case 6:
                    song.boxes = all.filter { _ in Bool.random(using: &random) }
                    r.replaceSong(song)
                default:
                    for index in song.boxes.indices {
                        song.boxes[index].rings[0].toggle(step: Int.random(in: 0..<16, using: &random))
                        song.boxes[index].feel.swing = Double.random(in: 0.5...0.75, using: &random)
                    }
                    r.replaceSong(song)
                }
                out += renderFrames(r, total: Int.random(in: 1...20_000, using: &random), block: block)
            }
            return out
        }
        let reference = session(block: 128)
        #expect(reference.contains { $0 != 0 })
        for block in [61, 1_000, 20_000] { expectSame(session(block: block), reference, "\(block)") }
    }
}
