import AVFAudio
import DrumCore
import Foundation
import Synchronization
import Testing
@testable import DrumAudio

/// Also run by itself in a release build; see scripts/test-core.sh.
@Suite(.serialized) struct RenderAllocationTests {
    private final class Object {}

    @Test func theCounterSeesMemoryCalls() throws {
        // Optimised, it would leave out memory that nobody uses.
        @_optimize(none) func useMemory() {
            for _ in 0..<10 { free(malloc(100)) }
            withExtendedLifetime(Object()) {}
            free(realloc(calloc(1, 100), 100_000))
        }
        let counts = try #require(AllocationCounter.count(useMemory))
        #expect(counts.allocations >= 12)
        #expect(counts.frees >= 12)
    }

    @Test func renderDoesNotAllocate() throws {
        let voices: [VoiceRole] = [.kick, .snare, .closedHat, .openHat, .pedalHat, .ride, .crash, .shaker]
        let feel = Feel(swing: 0.6, humanizeTiming: 1, humanizeVelocity: 1)
        let boxes = [Meter(4, 4), Meter(7, 8), Meter(5, 4)].map { meter in
            Box("\(meter)", meter, feel: feel, voices.map { Ring($0, 32, Array(0..<32)) })
        }
        var song = Song(boxes, bpm: 180, countIn: 1, trainer: TempoTrainer(isOn: true, everyLoops: 1, targetBPM: 300))
        let kits = (0..<8).map { _ in
            ResolvedKit(SynthKit.make(sampleRate: 48_000), fallback: nil, sampleRate: 48_000)
        }
        // Each one edited differently, and some without the box that is playing.
        let songs = (0..<40).map { index in
            song.boxes = index % 4 == 3 ? [boxes[index % 3]] : boxes
            song.countInBars = index % 2
            for box in song.boxes.indices { song.boxes[box].rings[index % 8].toggle(step: index % 32) }
            return song
        }

        // Stands in for the queues that take songs and kits off the audio thread.
        let retiredSongs = UnsafeMutablePointer<Song?>.allocate(capacity: songs.count)
        let retiredKits = UnsafeMutablePointer<ResolvedKit?>.allocate(capacity: kits.count)
        retiredSongs.initialize(repeating: nil, count: songs.count)
        retiredKits.initialize(repeating: nil, count: kits.count)
        defer {
            retiredSongs.deinitialize(count: songs.count)
            retiredKits.deinitialize(count: kits.count)
            retiredSongs.deallocate()
            retiredKits.deallocate()
        }
        let numbers = UnsafeMutablePointer<Int>.allocate(capacity: 3)
        numbers.initialize(repeating: 0, count: 3)
        defer { numbers.deallocate() }

        // Commands are made on the main thread. Doing that may allocate.
        let startAt = TransportCommand.startAt(boxID: boxes[2].id, countIn: false)
        let r = Renderer(sampleRate: 48_000, song: songs[0], kit: kits[0])
        r.retireSong = { retiredSongs[numbers[0]] = $0; numbers[0] += 1 }
        r.retireKit = { retiredKits[numbers[1]] = $0; numbers[1] += 1 }
        r.eventSink = { _, _ in numbers[2] += 1 }
        let out = UnsafeMutablePointer<Float>.allocate(capacity: 256)
        defer { out.deallocate() }

        // A new thread, as the audio thread will be: the Swift runtime may allocate at its first use on each thread.
        nonisolated(unsafe) let body = {
            var nextSong = 1, nextKit = 1, block = 0
            while block < 1_875 {                               // 10 s
                switch block % 375 {
                case 0: r.handle(.start)
                case 60: r.handle(.queue(boxes[1].id))
                case 100: r.handle(.setMode(.chain))
                case 200: r.handle(startAt)
                case 300: r.handle(.setMode(.jam))
                case 370: r.handle(.stop)
                default: break
                }
                if block % 47 == 30, nextSong < songs.count {
                    r.replaceSong(songs[nextSong])
                    nextSong += 1
                }
                if block % 230 < 2, block > 0, nextKit < kits.count {
                    r.replaceKit(kits[nextKit])                 // the second one comes too early on purpose
                    nextKit += 1
                }
                r.render(frameCount: 256, into: out, hostTimeSeconds: Double(block))
                block += 1
            }
        }
        let counts = try #require(AllocationCounter.countOnNewThread { body() })
        #expect(counts == AllocationCounter.Count(allocations: 0, frees: 0))
        // It was a busy ten seconds indeed.
        #expect(numbers[0] >= 37 && numbers[1] >= 6 && numbers[2] > 1_000)
        print("renderDoesNotAllocate: \(counts), \(numbers[2]) hits, \(numbers[0]) songs, \(numbers[1]) kits retired")
    }

    /// Another thread frees what the sinks get before they return, the worst a fast main thread can do. If the renderer
    /// still held on to any of it, the last release would be counted here.
    ///
    /// Not in debug builds, where the test's own code is not optimised and allocates.
    @Test(.enabled(if: isOptimised)) func replacedSongsAndKitsAreNeverFreedOnTheRenderThread() throws {
        func song(_ voice: VoiceRole) -> Song { Song([Box("A", [Ring(voice, 4, [0, 1, 2, 3])])]) }
        let r = Renderer(sampleRate: 48_000, song: song(.kick), kit: .constant(0.1, frames: 30_000))
        nonisolated(unsafe) let songs = UnsafeMutablePointer<Song?>.allocate(capacity: 7)
        nonisolated(unsafe) let kits = UnsafeMutablePointer<ResolvedKit?>.allocate(capacity: 7)
        for index in 0..<6 {
            (songs + index).initialize(to: song(.snare))
            (kits + index).initialize(to: .constant(0.1, frames: 30_000))
        }
        // The last slot is where the sinks put things.
        nonisolated(unsafe) let retiredSong = songs + 6, retiredKit = kits + 6
        retiredSong.initialize(to: nil)
        retiredKit.initialize(to: nil)
        let out = UnsafeMutablePointer<Float>.allocate(capacity: 10_000)
        defer {
            songs.deinitialize(count: 7).deallocate()
            kits.deinitialize(count: 7).deallocate()
            out.deallocate()
        }

        let handedOver = DispatchSemaphore(value: 0), freed = DispatchSemaphore(value: 0)
        let otherThread = BackgroundThread {
            for _ in 0..<12 {
                handedOver.wait()
                retiredSong.pointee = nil
                retiredKit.pointee = nil
                freed.signal()
            }
        }
        r.retireSong = { (song: consuming Song) in
            retiredSong.pointee = consume song
            handedOver.signal()
            freed.wait()
        }
        r.retireKit = { (kit: consuming ResolvedKit) in
            retiredKit.pointee = consume kit
            handedOver.signal()
            freed.wait()
        }
        nonisolated(unsafe) let body = {
            r.handle(.start)
            for index in 0..<6 {
                r.render(frameCount: 10_000, into: out)
                r.replaceSong(songs[index].take()!)
                r.replaceKit(kits[index].take()!)
                if index == 4 { r.handle(.stop) }
            }
            for _ in 0..<20 { r.render(frameCount: 10_000, into: out) }
        }
        let counts = try #require(AllocationCounter.countOnNewThread { body() })
        // Hangs if anything is not handed over.
        otherThread.join()
        #expect(counts == AllocationCounter.Count(allocations: 0, frees: 0))
    }
    /// The main thread publishes, gives commands and frees while another thread renders, as in the app. The blocks go
    /// through the very closure the source node calls.
    @Test func songsAreNeverReleasedOnTheRenderThread() throws {
        let voices: [VoiceRole] = [.kick, .snare, .closedHat, .openHat, .crash]
        let boxes = [Meter(4, 4), Meter(7, 8)].map { meter in
            Box("\(meter)", meter, voices.map { Ring($0, 32, Array(0..<32)) })
        }
        var song = Song(boxes, bpm: 300)
        func kit(_ level: Float) -> ResolvedKit { .constant(level, frames: 3_000) }
        let bridge = RenderBridge(sampleRate: 48_000, song: song, kit: kit(0.1))
        nonisolated(unsafe) let block = bridge.makeRenderBlock()
        nonisolated(unsafe) let goesOn = UnsafeMutablePointer<Atomic<Bool>>.allocate(capacity: 1)
        goesOn.initialize(to: Atomic(true))
        nonisolated(unsafe) let result = UnsafeMutablePointer<AllocationCounter.Count?>.allocate(capacity: 1)
        result.initialize(to: nil)
        defer {
            goesOn.deinitialize(count: 1).deallocate()
            result.deallocate()
        }

        let thread = BackgroundThread {
            let out = UnsafeMutablePointer<Float>.allocate(capacity: 256)
            let right = UnsafeMutablePointer<Float>.allocate(capacity: 256)
            let buffers = AudioBufferList.allocate(maximumBuffers: 2)
            buffers[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 1_024, mData: out)
            buffers[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 1_024, mData: right)
            let time = UnsafeMutablePointer<AudioTimeStamp>.allocate(capacity: 1)
            time.initialize(to: AudioTimeStamp())
            time.pointee.mFlags = .hostTimeValid
            let isSilence = UnsafeMutablePointer<ObjCBool>.allocate(capacity: 1)
            isSilence.initialize(to: false)
            result.pointee = AllocationCounter.count {
                while goesOn.pointee.load(ordering: .relaxed) {
                    time.pointee.mHostTime = mach_absolute_time()
                    _ = block(isSilence, time, 256, buffers.unsafeMutablePointer)
                    usleep(50)
                }
            }
            out.deallocate()
            right.deallocate()
            free(buffers.unsafeMutablePointer)
            time.deallocate()
            isSilence.deallocate()
        }

        var hits = 0, songs = 0, kits = 0
        bridge.send(.start)
        for round in 0..<3_000 {
            song.boxes = round % 7 == 3 ? [boxes[1]] : boxes
            song.boxes[0].rings[round % 5].toggle(step: round % 32)
            bridge.publish(song: song)
            songs += 1
            if round % 10 == 0 {
                bridge.publish(kit: kit(Float(round % 9) / 10))
                kits += 1
            }
            if round % 50 == 20 { bridge.send(.queue(boxes[round % 2].id)) }
            if round % 500 == 490 { bridge.send(.setMode(.chain)) }
            if round % 600 == 590 {
                bridge.send(.stop)
                bridge.send(.start)
            }
            if round % 600 == 593 {
                bridge.send([.stop, .select(boxes[1].id), .start])
            }
            if round % 400 == 300 { bridge.park() }
            if round % 400 == 330 { bridge.unpark() }
            if round % 3 == 0 { bridge.drainRetired() }
            while bridge.midiEvents.pop() != nil { hits += 1 }
            usleep(100)
        }
        goesOn.pointee.store(false, ordering: .relaxed)
        thread.join()
        let counts = try #require(result.pointee)
        #expect(counts == AllocationCounter.Count(allocations: 0, frees: 0))
        #expect(hits > 1_000)
        print("songsAreNeverReleasedOnTheRenderThread: \(counts), \(hits) MIDI events, \(songs) songs and \(kits) kits published")
    }
}

private let isOptimised: Bool = {
    #if DEBUG
    false
    #else
    true
    #endif
}()
