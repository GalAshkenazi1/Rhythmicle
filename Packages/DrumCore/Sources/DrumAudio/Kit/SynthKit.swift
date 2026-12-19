import Accelerate
import DrumCore
import Foundation

/// The built-in drum kit, computed from sines, square waves and seeded noise, so it needs no sample files and is
/// identical at every launch. Takes a while to build: never call it on the audio thread.
public enum SynthKit {
    public static let id = Song.builtInKitID

    public static func make(sampleRate: Double) -> Kit {
        precondition(sampleRate > 0)
        let synth = Synth(sampleRate: sampleRate)
        let hatMetal = synth.squares(hatOscillators, seconds: 0.6) { highPass($0, cutoff: 7_000) }

        let samples = Dictionary(uniqueKeysWithValues: VoiceRole.allCases.map { role in
            let signal = signal(for: role, synth: synth, hatMetal: hatMetal)
            return (role, SampleBuffer(frames: finished(signal), sampleRate: sampleRate))
        })
        return Kit(id: id, name: "Synth", samples: samples)
    }

    private static let hatOscillators = [205.3, 304.4, 369.6, 522.7, 540, 800]

    private static func signal(for role: VoiceRole, synth: Synth, hatMetal: [Double]) -> [Double] {
        func hat(decay: Double, seconds: Double) -> [Double] {
            synth.decaying(Array(hatMetal.prefix(synth.frameCount(seconds))), decay: decay)
        }
        func tom(_ frequency: Double) -> [Double] {
            synth.sine(from: frequency * 1.3, to: frequency, sweep: 0.04, decay: 0.15, seconds: 0.6)
        }

        switch role {
        case .kick:
            return synth.sine(from: 150, to: 50, sweep: 0.03, decay: 0.12, seconds: 0.45)
        case .snare:
            let body = synth.sine(185, decay: 0.05, seconds: 0.25)
            let wires = synth.noise(seed: 1, seconds: 0.25, .bandPass(2_000, q: 0.5))
            return mix(body, 0.5, synth.decaying(wires, decay: 0.08), 1.4)
        case .rim:
            let tone = synth.sine(1_700, decay: 0.008, seconds: 0.05)
            let stick = synth.noise(seed: 2, seconds: 0.05, .bandPass(3_000, q: 0.5))
            return mix(tone, 0.8, synth.decaying(stick, decay: 0.004), 0.8)
        case .clap:
            // Three hands 10 ms apart, then the room.
            return synth.shaped(synth.noise(seed: 3, seconds: 0.35, .bandPass(1_300, q: 1))) { t in
                t < 0.03 ? exp(-t.truncatingRemainder(dividingBy: 0.01) / 0.004) : exp(-(t - 0.03) / 0.06)
            }
        case .closedHat:
            return hat(decay: 0.03, seconds: 0.1)
        case .openHat:
            return hat(decay: 0.25, seconds: 0.6)
        case .pedalHat:
            return hat(decay: 0.015, seconds: 0.06)
        case .tomLow:
            return tom(90)
        case .tomMid:
            return tom(130)
        case .tomHigh:
            return tom(180)
        case .ride:
            let metal = synth.squares(hatOscillators, seconds: 1.8) { highPass($0, cutoff: 5_000) }
            let air = synth.noise(seed: 4, seconds: 1.8, .bandPass(9_000, q: 1))
            return synth.decaying(mix(metal, 1, air, 0.3), decay: 0.6)
        case .crash:
            let metal = synth.squares(hatOscillators, seconds: 1.8) { highPass($0, cutoff: 4_000) }
            let wash = synth.noise(seed: 5, seconds: 1.8, .highPass(3_000))
            return synth.decaying(mix(metal, 0.5, wash, 1), decay: 1)
        case .cowbell:
            let bell = synth.squares([587, 845], seconds: 0.4) { bandPass($0, centre: 1_500, q: 0.7) }
            return synth.decaying(bell, decay: 0.1)
        case .clave:
            return synth.sine(2_500, decay: 0.03, seconds: 0.15)
        case .shaker:
            return synth.shaped(synth.noise(seed: 6, seconds: 0.2, .highPass(5_000))) { t in
                t < 0.015 ? t / 0.015 : exp(-(t - 0.015) / 0.04)
            }
        case .click:
            return synth.sine(1_500, decay: .infinity, seconds: 0.015)
        }
    }

    private static func mix(_ a: [Double], _ gainA: Double, _ b: [Double], _ gainB: Double) -> [Double] {
        zip(a, b).map { $0 * gainA + $1 * gainB }
    }

    /// Fades the last quarter to exactly zero, so that no sample ends in a click, and sets the peak to 0.9.
    private static func finished(_ signal: [Double]) -> [Float] {
        var signal = signal
        let fade = signal.count / 4
        for i in 0..<fade {
            signal[signal.count - 1 - i] *= 0.5 - 0.5 * cos(.pi * Double(i) / Double(fade))
        }
        let peak = signal.reduce(0) { max($0, abs($1)) }
        return signal.map { Float($0 / peak * 0.9) }
    }

    /// The signal that `build` makes, built again if it exceeds the loudest level that its parts can add up to.
    ///
    /// Once, on an Intel Mac, half an AVX-512 register was lost inside `vForce.sin`. Four frames came out enormous, and
    /// setting the peak to 0.9 then left the hi-hats silent.
    static func plausible(_ build: () -> (signal: [Double], loudest: Double)) -> [Double] {
        var (signal, loudest) = build()
        for _ in 0..<2 where !(vDSP.maximumMagnitude(signal) <= loudest + 0.001) { (signal, loudest) = build() }
        return signal
    }

    /// Gain of a fourth-order Butterworth high-pass.
    private static func highPass(_ frequency: Double, cutoff: Double) -> Double {
        1 / (1 + pow(cutoff / frequency, 8)).squareRoot()
    }

    /// Gain of a second-order band-pass, 1 at its centre.
    private static func bandPass(_ frequency: Double, centre: Double, q: Double) -> Double {
        let detune = q * (frequency / centre - centre / frequency)
        return 1 / (1 + detune * detune).squareRoot()
    }
}

/// The building blocks of the recipes at one sample rate. They make next to nothing above 20 kHz, so a higher rate gives
/// the same sound rather than more treble.
private struct Synth {
    let sampleRate: Double

    func frameCount(_ seconds: Double) -> Int {
        Int((seconds * sampleRate).rounded())
    }

    func shaped(_ signal: [Double], by envelope: (_ seconds: Double) -> Double) -> [Double] {
        signal.enumerated().map { $1 * envelope(Double($0) / sampleRate) }
    }

    func decaying(_ signal: [Double], decay: Double) -> [Double] {
        shaped(signal) { exp(-$0 / decay) }
    }

    func sine(_ frequency: Double, decay: Double, seconds: Double) -> [Double] {
        sine(from: frequency, to: frequency, sweep: 1, decay: decay, seconds: seconds)
    }

    /// A decaying sine whose frequency falls exponentially from `start` to `end` with time constant `sweep`.
    func sine(from start: Double, to end: Double, sweep: Double, decay: Double, seconds: Double) -> [Double] {
        (0..<frameCount(seconds)).map { i in
            let t = Double(i) / sampleRate
            let cycles = end * t + (start - end) * sweep * (1 - exp(-t / sweep))
            return sin(2 * .pi * cycles) * exp(-t / decay)
        }
    }

    /// Square waves built from their odd harmonics below the hearing limit, which cannot alias. `response` is the filter
    /// they pass through: the gain at a frequency.
    func squares(_ frequencies: [Double], seconds: Double, response: (_ frequency: Double) -> Double) -> [Double] {
        SynthKit.plausible { partials(of: frequencies, seconds: seconds, response: response) }
    }

    private func partials(of frequencies: [Double], seconds: Double,
                          response: (_ frequency: Double) -> Double) -> (signal: [Double], loudest: Double) {
        let limit = min(20_000, sampleRate * 0.45)
        let count = frameCount(seconds)
        var out = [Double](repeating: 0, count: count), loudest = 0.0
        for (index, frequency) in frequencies.enumerated() {
            // Squares that all started together would open with one spike far louder than the rest.
            let start = (Double(index) * 0.618).truncatingRemainder(dividingBy: 1)
            for harmonic in stride(from: 1.0, through: limit / frequency, by: 2) {
                let gain = response(frequency * harmonic) / harmonic
                guard gain * harmonic > 0.003 else { continue }
                // Accelerate, because adding hundreds of partials frame by frame is very slow in a debug build.
                let phases = vDSP.ramp(withInitialValue: 2 * .pi * start * harmonic,
                                       increment: 2 * .pi * frequency * harmonic / sampleRate, count: count)
                out = vDSP.add(multiplication: (vForce.sin(phases), gain), out)
                loudest += abs(gain)
            }
        }
        return (out, loudest)
    }

    /// Filtered white noise. Equally strong per hertz at every sample rate.
    func noise(seed: UInt64, seconds: Double, _ filter: Filter) -> [Double] {
        var random = SeededRandom(seed: seed)
        let density = (sampleRate / 48_000).squareRoot()
        let white = (0..<frameCount(seconds)).map { _ in random.unit() * density }
        // Twice, or what is left above 20 kHz would use up part of the peak level at high sample rates.
        return filtered(filtered(filtered(white, filter), .lowPass(16_000)), .lowPass(16_000))
    }

    enum Filter {
        case lowPass(Double), highPass(Double), bandPass(Double, q: Double)
    }

    /// Second-order filters from the Audio EQ Cookbook (Robert Bristow-Johnson).
    private func filtered(_ signal: [Double], _ filter: Filter) -> [Double] {
        let (frequency, q) = switch filter {
        case .lowPass(let cutoff), .highPass(let cutoff): (cutoff, 0.5.squareRoot())
        case .bandPass(let centre, let q): (centre, q)
        }
        let w = 2 * .pi * min(frequency / sampleRate, 0.45)
        let alpha = sin(w) / (2 * q)
        let (b0, b1, b2) = switch filter {
        case .lowPass: ((1 - cos(w)) / 2, 1 - cos(w), (1 - cos(w)) / 2)
        case .highPass: ((1 + cos(w)) / 2, -(1 + cos(w)), (1 + cos(w)) / 2)
        case .bandPass: (alpha, 0.0, -alpha)
        }
        let a0 = 1 + alpha, a1 = -2 * cos(w), a2 = 1 - alpha
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        return signal.map { x in
            let y = (b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0
            (x2, x1, y2, y1) = (x1, x, y1, y)
            return y
        }
    }
}
