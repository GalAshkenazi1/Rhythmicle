import DrumCore

/// The sounds that are playing right now, oldest first. All memory is allocated in `init`.
///
/// Up to `capacity` voices sound in full. One more, and the oldest of them is faded out beside the new one, because cutting
/// it off would click. Voices that are fading, choked hats included, use extra slots, and there is a fixed number of
/// those too: at most `capacity + fadingVoices` voices are ever mixed.
///
/// Belongs to the renderer and runs on the render thread. The order matters: adding floats in another order gives
/// slightly different sums, and a render must not depend on how it is cut into blocks.
struct VoicePool: ~Copyable {
    private struct Voice {
        var role: VoiceRole
        var gain: Float
        /// Set once the renderer has switched kits; the voice goes on with the sample it started with.
        var usesPreviousKit = false
        /// The next frame of the sample.
        var position = 0
        /// Frames until a choked or replaced voice is silent; nil if it sounds in full.
        var fadeLeft: Int?
    }

    private let capacity: Int
    private let fadeLength: Int
    private let voices: UnsafeMutablePointer<Voice>
    private(set) var count = 0

    /// Only more than this many hits within one fade, far denser than music, can still cut a voice off.
    static let fadingVoices = 64

    init(capacity: Int, fadeLength: Int) {
        self.capacity = max(capacity, 1)
        self.fadeLength = max(fadeLength, 1)
        voices = .allocate(capacity: self.capacity + Self.fadingVoices)
    }

    deinit { voices.deallocate() }

    /// Starts a sound of the current kit, if need be in place of the oldest one that is not fading yet.
    mutating func start(_ role: VoiceRole, gain: Float) {
        var sounding = 0, oldest = 0
        for index in (0..<count).reversed() where voices[index].fadeLeft == nil {
            sounding += 1
            oldest = index
        }
        if sounding >= capacity { voices[oldest].fadeLeft = fadeLength }
        if count == capacity + Self.fadingVoices { removeMostFadedVoice() }
        (voices + count).initialize(to: Voice(role: role, gain: gain))
        count += 1
    }

    private mutating func removeMostFadedVoice() {
        var most = 0
        for index in 1..<count where voices[index].fadeLeft ?? .max < voices[most].fadeLeft ?? .max { most = index }
        for index in (most + 1)..<count { voices[index - 1] = voices[index] }
        count -= 1
    }

    /// Fades out every open hat that is not fading already.
    mutating func chokeOpenHats() {
        for index in 0..<count where voices[index].role == .openHat && voices[index].fadeLeft == nil {
            voices[index].fadeLeft = fadeLength
        }
    }

    /// Adds the next `frames` frames of every voice to `out` and drops the voices that have ended.
    mutating func mix(frames: Int, into out: UnsafeMutablePointer<Float>, kit: ResolvedKit, previousKit: ResolvedKit?) {
        var kept = 0
        for index in 0..<count {
            var voice = voices[index]
            let sample = voice.usesPreviousKit ? previousKit?.sample(for: voice.role) : kit.sample(for: voice.role)
            guard let sample else { continue }
            let goesOn = sample.frames.withUnsafeBufferPointer {
                add(&voice, sample: $0, frames: frames, to: out)
            }
            if goesOn {
                voices[kept] = voice
                kept += 1
            }
        }
        count = kept
    }

    /// Returns whether the voice has anything left to play.
    private func add(_ voice: inout Voice, sample: UnsafeBufferPointer<Float>, frames: Int,
                     to out: UnsafeMutablePointer<Float>) -> Bool {
        var length = min(frames, sample.count - voice.position)
        let start = voice.position, gain = voice.gain
        if let fadeLeft = voice.fadeLeft {
            length = min(length, fadeLeft)
            for i in 0..<length {
                out[i] += sample[start + i] * gain * (Float(fadeLeft - i) / Float(fadeLength))
            }
            voice.fadeLeft = fadeLeft - length
        } else {
            for i in 0..<length { out[i] += sample[start + i] * gain }
        }
        voice.position += length
        return voice.position < sample.count && voice.fadeLeft != 0
    }

    // MARK: Kits

    /// Call when the current kit becomes the previous one. No voice may still use the kit before that.
    mutating func currentKitBecamePrevious() {
        for index in 0..<count { voices[index].usesPreviousKit = true }
    }

    func isPlaying(previousKit: Bool) -> Bool {
        for index in 0..<count where voices[index].usesPreviousKit == previousKit { return true }
        return false
    }
}
