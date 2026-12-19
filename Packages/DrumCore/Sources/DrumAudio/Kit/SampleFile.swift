import Accelerate
import AVFoundation

/// Reading and writing one drum sound as an audio file.
enum SampleFile {
    static let maxSeconds = 4.0
    /// How far into a file its sound may start.
    static let maxSilenceSeconds = 10.0
    /// Nothing louder than this counts as silence.
    private static let silence: Float = 0.001
    /// 20 dB above full scale. Real recordings stay below 2, so anything louder is not sound.
    private static let maxPeak: Float = 10

    /// Why a file cannot be used, in words that follow its name.
    enum Failure: String, Error, CustomStringConvertible {
        case unreadable = "could not be read"
        case empty = "is empty"
        case damaged = "is damaged"
        case silent = "is silent"
        case silentStart = "has no sound in its first 10 s"
        case noisyStart = "has a long stretch of faint noise before its sound"
        case cancelsOut = "cancels itself out when its channels are mixed to mono"

        var description: String { rawValue }
    }

    struct OneShot {
        let sample: SampleBuffer
        /// What the user should know about it, in words that follow the file's name.
        let warnings: [String]
    }

    /// A drum sound as saved by `write`: mono at `sampleRate`, otherwise unchanged. At most `maxSeconds` of it.
    static func read(_ url: URL, sampleRate: Double) throws(Failure) -> SampleBuffer {
        let source = try start(of: url, seconds: maxSeconds)
        guard !source.frames.isEmpty else { throw .empty }
        guard source.peak <= maxPeak else { throw .damaged }
        return SampleBuffer(frames: try converted(source.frames[...], from: source.sampleRate, to: sampleRate),
                            sampleRate: sampleRate)
    }

    /// The first sound in any audio file, made ready for a kit: mono at `sampleRate`, without the silence before it,
    /// and at most `maxSeconds` long. Reads no more of the file than it needs. A sound that ends abruptly, in the file or
    /// because it is cut short here, fades out, so that it does not end in a click.
    static func readOneShot(_ url: URL, sampleRate: Double) throws(Failure) -> OneShot {
        let source = try start(of: url, seconds: maxSilenceSeconds + maxSeconds)
        guard !source.frames.isEmpty else { throw .empty }
        guard source.peak <= maxPeak else { throw .damaged }

        let head = source.frames.prefix(Int(maxSilenceSeconds * source.sampleRate))
        let peak = vDSP.maximumMagnitude(head)
        guard peak >= silence else {
            if vDSP.maximumMagnitude(source.frames) >= silence { throw .silentStart }
            if source.peak >= silence { throw .cancelsOut }
            throw source.isWhole ? .silent : .silentStart
        }

        // The sound starts where it first comes within 50 dB of its peak. Keep 1 ms before that.
        let onset = head.firstIndex { abs($0) > peak * 0.00316 } ?? 0
        let cut = max(0, onset - Int(source.sampleRate / 1_000))
        let kept = source.frames[cut...]

        // Noise that is too loud for silence, and the sound comes too late: 30 dB below the loudest part is not it.
        let keptPeak = vDSP.maximumMagnitude(kept.prefix(Int(maxSeconds * source.sampleRate)))
        guard keptPeak >= vDSP.maximumMagnitude(source.frames) * 0.03 else { throw .noisyStart }

        let isTooLong = Double(kept.count) > maxSeconds * source.sampleRate
        var frames = try converted(kept, from: source.sampleRate, to: sampleRate)
        if cut > 0 {
            // Over before the sound starts.
            let length = min(Int(Double(onset - cut) / source.sampleRate * sampleRate), frames.count)
            for i in 0..<length { frames[i] *= raisedCosine(Double(i) / Double(length)) }
        }
        if isTooLong || source.isCutOff || vDSP.maximumMagnitude(frames.suffix(8)) > peak * 0.01 {
            fadeOut(&frames, over: min(Int(0.005 * sampleRate), frames.count / 4))
        }

        var warnings: [String] = []
        let milliseconds = Int((Double(cut) / source.sampleRate * 1_000).rounded())
        if milliseconds > 20 { warnings.append("had \(milliseconds) ms of silence at the start, which was cut") }
        if isTooLong {
            warnings.append("trimmed to 4 s")
        } else if source.isCutOff {
            warnings.append("is cut off, so the end of the sound may be missing")
        }
        return OneShot(sample: SampleBuffer(frames: frames, sampleRate: sampleRate), warnings: warnings)
    }

    /// Writes 32-bit float, so that reading it back gives exactly the same frames.
    static func write(_ sample: SampleBuffer, to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sample.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        guard let buffer = buffer(sample.frames, sampleRate: sample.sampleRate) else { throw Failure.unreadable }
        try file.write(from: buffer)
    }

    /// The start of a file.
    private struct Source {
        /// The average of the channels.
        var frames: [Float] = []
        let sampleRate: Double
        /// The highest level in any one channel.
        var peak: Float = 0
        /// Whether the file has no more than `frames`.
        var isWhole = false
        /// Whether `frames` ends before the end that the file promises.
        var isCutOff = false
    }

    /// Reads a little more than `seconds`, because the resampler looks ahead.
    private static func start(of url: URL, seconds: Double) throws(Failure) -> Source {
        guard let file = try? AVAudioFile(forReading: url) else { throw .unreadable }
        let format = file.processingFormat, channels = Int(format.channelCount)
        let chunk: AVAudioFrameCount = 16_384
        guard (1_000...1_000_000).contains(format.sampleRate),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { throw .unreadable }

        var source = Source(sampleRate: format.sampleRate)
        let limit = Int((seconds + 0.1) * format.sampleRate)
        while source.frames.count < limit, file.framePosition < file.length {
            do {
                try file.read(into: buffer, frameCount: min(chunk, AVAudioFrameCount(limit - source.frames.count)))
            } catch {
                // A file that breaks off is still worth having.
                guard !source.frames.isEmpty else { throw .unreadable }
                source.isCutOff = true
                break
            }
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            var sum = [Float](repeating: 0, count: Int(buffer.frameLength))
            for channel in 0..<channels {
                let samples = UnsafeBufferPointer(start: data[channel], count: sum.count)
                // One such value would silence or blast everything mixed with it.
                guard samples.allSatisfy(\.isFinite) else { throw .damaged }
                source.peak = max(source.peak, vDSP.maximumMagnitude(samples))
                vDSP.add(sum, samples, result: &sum)
            }
            source.frames += vDSP.divide(sum, Float(channels))
        }
        source.isWhole = source.frames.count < limit
        if source.isWhole, isCutOffWAV(url) { source.isCutOff = true }
        return source
    }

    /// Whether a WAV file is shorter than its header says. `AVAudioFile` does not tell; for other types it throws.
    private static func isCutOffWAV(_ url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        func bytes(_ count: Int, at offset: UInt64) -> [UInt8]? {
            guard (try? file.seek(toOffset: offset)) != nil, let data = try? file.read(upToCount: count),
                  data.count == count else { return nil }
            return Array(data)
        }
        guard let end = try? file.seekToEnd(), let header = bytes(12, at: 0),
              header.starts(with: Array("RIFF".utf8)), header.suffix(4) == Array("WAVE".utf8)[...] else { return false }
        var offset: UInt64 = 12
        for _ in 0..<100 {
            guard let chunk = bytes(8, at: offset) else { return false }
            let size = chunk[4...].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            if chunk.starts(with: Array("data".utf8)) {
                // Programs that write while recording leave a huge number here.
                return size < 0x7FFF_0000 && offset + 8 + size > end
            }
            offset += 8 + size + size % 2
        }
        return false
    }

    /// At another sample rate, and at most `maxSeconds` long.
    private static func converted(_ source: ArraySlice<Float>, from sourceRate: Double,
                                  to sampleRate: Double) throws(Failure) -> [Float] {
        let seconds = min(maxSeconds, Double(source.count) / sourceRate)
        let count = max(1, Int((seconds * sampleRate).rounded()))
        guard sourceRate != sampleRate else { return Array(source.prefix(count)) }
        // With what the resampler looks ahead at.
        let input = Array(source.prefix(Int((maxSeconds + 0.1) * sourceRate)))
        let frames = try resampled(input, from: sourceRate, to: sampleRate, capacity: count)
        return frames + repeatElement(0, count: count - frames.count)
    }

    /// Band-limited, and without latency: frame 0 stays at time 0.
    private static func resampled(_ source: [Float], from sourceRate: Double, to sampleRate: Double,
                                  capacity: Int) throws(Failure) -> [Float] {
        guard let input = buffer(source, sampleRate: sourceRate),
              let output = buffer([Float](repeating: 0, count: capacity), sampleRate: sampleRate),
              let converter = AVAudioConverter(from: input.format, to: output.format) else { throw .unreadable }
        converter.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        converter.primeMethod = .normal

        // The converter calls the block on this thread, before `convert` returns.
        nonisolated(unsafe) var remaining: AVAudioPCMBuffer? = input
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, status in
            defer { remaining = nil }
            status.pointee = remaining == nil ? .endOfStream : .haveData
            return remaining
        }
        guard status != .error, let data = output.floatChannelData else { throw .unreadable }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(output.frameLength)))
    }

    private static func buffer(_ frames: [Float], sampleRate: Double) -> AVAudioPCMBuffer? {
        guard !frames.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames.count)),
              let data = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames.count)
        frames.withUnsafeBufferPointer { data[0].update(from: $0.baseAddress!, count: frames.count) }
        return buffer
    }

    private static func fadeOut(_ frames: inout [Float], over length: Int) {
        for i in 0..<length { frames[frames.count - 1 - i] *= raisedCosine(Double(i) / Double(length)) }
    }

    /// From 0 to 1 without corners.
    private static func raisedCosine(_ x: Double) -> Float {
        Float(0.5 - 0.5 * cos(.pi * x))
    }
}
