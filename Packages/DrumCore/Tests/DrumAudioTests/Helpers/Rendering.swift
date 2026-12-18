import DrumCore
import Foundation
@testable import DrumAudio

/// A started event and the frame it started on, counted from the renderer's first frame.
struct StartedEvent: Equatable {
    var frame: Int64
    var event: ScheduledEvent
}

func renderFrames(_ r: Renderer, total: Int, block: Int) -> [Float] {
    // Filled with rubbish, so that a renderer that adds to its output, or skips part of it, is caught.
    var out = [Float](repeating: 99, count: total)
    out.withUnsafeMutableBufferPointer { buffer in
        var done = 0
        while done < total {
            let count = min(block, total - done)
            r.render(frameCount: count, into: buffer.baseAddress! + done)
            done += count
        }
    }
    return out
}

/// Renders without keeping the sound; returns the events started meanwhile.
func startedEvents(_ r: Renderer, total: Int, block: Int) -> [StartedEvent] {
    var started: [StartedEvent] = []
    let outerSink = r.eventSink
    defer { r.eventSink = outerSink }
    var blockStart = r.framesRendered
    r.eventSink = { started.append(StartedEvent(frame: blockStart + Int64($1), event: $0)) }
    var scratch = [Float](repeating: 0, count: block)
    var left = total
    while left > 0 {
        blockStart = r.framesRendered
        r.render(frameCount: min(block, left), into: &scratch)
        left -= block
    }
    return started
}

func onsets(_ x: [Float]) -> [Int] {
    x.indices.filter { x[$0] != 0 }
}

extension ResolvedKit {
    static func impulse(sampleRate: Double = 48_000) -> ResolvedKit {
        ResolvedKit(ImpulseKit.make(sampleRate: sampleRate), fallback: nil, sampleRate: sampleRate)
    }

    /// `role` is a constant `value` for `seconds`; every other role is one impulse.
    static func long(_ role: VoiceRole, _ value: Float, seconds: Double, sampleRate: Double = 48_000) -> ResolvedKit {
        ResolvedKit(ImpulseKit.long(role: role, value: value, seconds: seconds, sampleRate: sampleRate), fallback: nil,
                    sampleRate: sampleRate)
    }

    /// Every role is `value` for `frames` frames.
    static func constant(_ value: Float, frames: Int = 1, sampleRate: Double = 48_000) -> ResolvedKit {
        let sample = SampleBuffer(frames: Array(repeating: value, count: frames), sampleRate: sampleRate)
        let samples = Dictionary(uniqueKeysWithValues: VoiceRole.allCases.map { ($0, sample) })
        return ResolvedKit(Kit(id: "constant", name: "Constant", samples: samples), fallback: nil,
                           sampleRate: sampleRate)
    }
}

extension Ring {
    init(_ voice: VoiceRole, _ stepCount: Int, _ steps: [Int], velocity: Double = 1) {
        self.init(voice: voice, stepCount: stepCount, hits: steps.map { Hit(step: $0, velocity: velocity) })
    }
}

extension Box {
    /// In 4/4.
    init(_ name: String, bpm: Double? = nil, feel: Feel = Feel(), _ rings: [Ring]) {
        self.init(name, Meter(4, 4), bpm: bpm, feel: feel, rings)
    }

    init(_ name: String, _ meter: Meter, bpm: Double? = nil, feel: Feel = Feel(), _ rings: [Ring]) {
        self.init(name: name, meter: meter, bpmOverride: bpm, rings: rings, feel: feel)
    }
}

extension Song {
    init(_ boxes: [Box], bpm: Double = 120, countIn: Int = 0, trainer: TempoTrainer = TempoTrainer()) {
        self.init(name: "Test", bpm: bpm, boxes: boxes, chain: boxes.map { ChainEntry(boxID: $0.id, repeats: 1) },
                  countInBars: countIn, tempoTrainer: trainer)
    }
}
