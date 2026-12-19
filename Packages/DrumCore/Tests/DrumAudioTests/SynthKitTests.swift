import DrumCore
import Foundation
import Testing
@testable import DrumAudio

@Test func synthKitHasEveryRole() { let k = SynthKit.make(sampleRate: 48_000)
    for r in VoiceRole.allCases { #expect(k.samples[r] != nil, "\(r)") } }
@Test func samplesAreSaneAndImmediate() { let k = SynthKit.make(sampleRate: 48_000)
    for (r, s) in k.samples {
        let peak = s.frames.map(abs).max()!
        #expect(peak > 0.1 && peak <= 1.0, "\(r)"); #expect(Double(s.frames.count) / 48_000 <= 2.0, "\(r)")
        let onset = s.frames.firstIndex { abs($0) > 0.01 }!
        #expect(onset < 96, "\(r) starts within 2 ms")
    } }
@Test func synthKitIsDeterministic() { #expect(SynthKit.make(sampleRate: 44_100).samples == SynthKit.make(sampleRate: 44_100).samples) }
@Test func newSongsUseTheSynthKit() { #expect(Song.blank(name: "").kitID == SynthKit.id) }
@Test func resolvedKitFillsEverySlot() {
    let synth = SynthKit.make(sampleRate: 48_000), own = SampleBuffer(frames: [0.5], sampleRate: 48_000)
    let r = ResolvedKit(Kit(id: "p", name: "P", samples: [.kick: own]), fallback: synth, sampleRate: 48_000)
    #expect(r.sample(for: .kick) == own)
    for role in VoiceRole.allCases where role != .kick { #expect(r.sample(for: role) == synth.samples[role], "\(role)") }
}

@Test func everyRoleHasItsOwnSlot() {
    #expect(VoiceRole.allCases.map(\.slot).sorted() == Array(VoiceRole.allCases.indices))
}

@Test func resolvedKitSkipsSamplesAtAnotherRate() {
    let wrong = SampleBuffer(frames: [0.5], sampleRate: 44_100), right = SampleBuffer(frames: [0.25], sampleRate: 48_000)
    let own = Kit(id: "p", name: "P", samples: [.kick: wrong, .snare: wrong])
    let resolved = ResolvedKit(own, fallback: Kit(id: "f", name: "F", samples: [.kick: right, .rim: wrong]),
                               sampleRate: 48_000)
    #expect(resolved.sampleRate == 48_000)
    #expect(resolved.sample(for: .kick) == right)
    #expect(resolved.sample(for: .snare) == nil)
    #expect(resolved.sample(for: .rim) == nil)
    #expect(ResolvedKit(own, fallback: nil, sampleRate: 48_000).sample(for: .kick) == nil)
}

/// Kits shared by the tests below: building one is slow in a debug build.
private enum Built {
    static let kits = [44_100.0, 48_000, 96_000].map { (rate: $0, kit: SynthKit.make(sampleRate: $0)) }
}

@Test func samplesPeakAtTheSameLevelAndEndInSilence() {
    for (rate, kit) in Built.kits {
        for (role, sample) in kit.samples {
            #expect(sample.sampleRate == rate)
            #expect(abs(sample.frames.map(abs).max()! - 0.9) < 0.0001, "\(role) at \(rate)")
            #expect(abs(sample.frames.last!) < 0.001, "\(role) at \(rate)")
            let mean = sample.frames.reduce(0) { $0 + Double($1) } / Double(sample.frames.count)
            #expect(abs(mean) < 0.01, "\(role) at \(rate) has an offset of \(mean)")
        }
    }
}

@Test func samplesSoundTheSameAtEveryRate() throws {
    let reference = Built.kits[1].kit
    for (rate, kit) in Built.kits where rate != 48_000 {
        for role in VoiceRole.allCases {
            let a = try #require(reference.samples[role]), b = try #require(kit.samples[role])
            let lengthA = Double(a.frames.count) / 48_000, lengthB = Double(b.frames.count) / rate
            #expect(abs(lengthA - lengthB) < 0.0001, "\(role) at \(rate)")
            // The noise differs from rate to rate, and with it the peak every sample is levelled by.
            #expect(abs(levelDifference(a, b)) < 2, "\(role) at \(rate)")
            #expect(abs(brightness(b) / brightness(a) - 1) < 0.1, "\(role) at \(rate)")
        }
    }
}

/// How much louder `b` is than `a` over the whole sample, in decibels.
private func levelDifference(_ a: SampleBuffer, _ b: SampleBuffer) -> Double {
    func power(_ s: SampleBuffer) -> Double {
        s.frames.reduce(0) { $0 + Double($1) * Double($1) } / Double(s.frames.count)
    }
    return 10 * log10(power(b) / power(a))
}

/// The root-mean-square frequency, in hertz, judged by how much neighbouring frames differ. Exact for a single sine.
private func brightness(_ sample: SampleBuffer) -> Double {
    let x = sample.frames.map(Double.init)
    let steps = zip(x, x.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0) * ($1.1 - $1.0) }
    let power = x.reduce(0) { $0 + $1 * $1 }
    return sample.sampleRate / .pi * asin((steps / power).squareRoot() / 2)
}

/// A square wave sampled naively folds its upper harmonics back below Nyquist, where they ring as unrelated tones.
/// Everything in the cowbell must sit on a harmonic of its two oscillators.
@Test func squareWavesDoNotAlias() throws {
    for (rate, kit) in Built.kits.prefix(2) {
        let cowbell = try #require(kit.samples[.cowbell])
        let harmonic = magnitude(cowbell, at: 587 * 3)
        // 845 Hz × 29 = 24_505 Hz and 587 Hz × 41 = 24_067 Hz are the first harmonics that fold at 48 kHz;
        // 845 × 27 = 22_815 Hz and 587 × 39 = 22_893 Hz those at 44.1 kHz.
        let folding: [Double] = [845 * 27, 845 * 29, 587 * 39, 587 * 41]
        for source in folding where source > rate / 2 {
            #expect(magnitude(cowbell, at: rate - source) < harmonic * 0.001, "\(source) Hz at \(rate)")
        }
    }
}

/// The strength of one frequency, Hann-windowed so that neighbouring partials do not leak into it.
private func magnitude(_ sample: SampleBuffer, at frequency: Double) -> Double {
    let count = Double(sample.frames.count)
    var re = 0.0, im = 0.0
    for (i, x) in sample.frames.enumerated() {
        let window = 0.5 - 0.5 * cos(2 * .pi * Double(i) / count)
        let phase = 2 * .pi * frequency * Double(i) / sample.sampleRate
        re += Double(x) * window * cos(phase)
        im += Double(x) * window * sin(phase)
    }
    return (re * re + im * im).squareRoot()
}

/// What a failure inside `vForce.sin` once made of the hi-hats: four enormous frames.
@Test func damagedSignalIsBuiltAgain() {
    let good = [0.5, -0.25, 1, -1, 0.75]
    for value in [-5.9e232, 1.1, .infinity] {
        var damaged = good
        damaged[2] = value
        var builds = 0
        let signal = SynthKit.plausible {
            builds += 1
            return (builds == 1 ? damaged : good, 1)
        }
        #expect(signal == good)
        #expect(builds == 2)
    }
}

@Test func soundSignalIsBuiltOnce() {
    var builds = 0
    _ = SynthKit.plausible {
        builds += 1
        return ([1, -1], 1)
    }
    #expect(builds == 1)
}
