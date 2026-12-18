import Accelerate
import AVFoundation

/// Reading and writing one drum sound as an audio file.
enum SampleFile {
    static let maxSeconds = 4.0

    enum Failure: Error {
        case unreadable, empty, damaged
    }

    /// The start of an audio file, at most `maxSeconds` of it, as mono at `sampleRate`. Reads no more of the file than
    /// it needs. A file that is cut short fades out, so that it does not end in a click.
    static func read(_ url: URL, sampleRate: Double) throws(Failure) -> (sample: SampleBuffer, wasTrimmed: Bool) {
        let (source, sourceRate) = try monoStart(of: url)
        guard !source.isEmpty else { throw .empty }
        // One such value would silence or blast everything mixed with it.
        guard source.allSatisfy(\.isFinite) else { throw .damaged }

        let wasTrimmed = Double(source.count) > maxSeconds * sourceRate
        let seconds = wasTrimmed ? maxSeconds : Double(source.count) / sourceRate
        let count = max(1, Int((seconds * sampleRate).rounded()))
        var frames = sourceRate == sampleRate
            ? source : try resampled(source, from: sourceRate, to: sampleRate, capacity: count)
        frames = Array(frames.prefix(count))
        frames += repeatElement(0, count: count - frames.count)
        if wasTrimmed { fadeOut(&frames, over: Int(0.005 * sampleRate)) }
        return (SampleBuffer(frames: frames, sampleRate: sampleRate), wasTrimmed)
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

    /// The average of the channels, for a little longer than `maxSeconds`: the resampler looks ahead.
    private static func monoStart(of url: URL) throws(Failure) -> (frames: [Float], sampleRate: Double) {
        do {
            let file = try AVAudioFile(forReading: url)
            let format = file.processingFormat, channels = Int(format.channelCount)
            let chunk: AVAudioFrameCount = 16_384
            guard (1_000...1_000_000).contains(format.sampleRate),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk)
            else { throw Failure.unreadable }

            let limit = Int((maxSeconds + 0.1) * format.sampleRate)
            var mono: [Float] = []
            while mono.count < limit, file.framePosition < file.length {
                try file.read(into: buffer, frameCount: min(chunk, AVAudioFrameCount(limit - mono.count)))
                guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
                var sum = [Float](repeating: 0, count: Int(buffer.frameLength))
                for channel in 0..<channels {
                    vDSP.add(sum, UnsafeBufferPointer(start: data[channel], count: sum.count), result: &sum)
                }
                mono += vDSP.divide(sum, Float(channels))
            }
            return (mono, format.sampleRate)
        } catch {
            throw .unreadable
        }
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
        let length = min(length, frames.count)
        for i in 0..<length {
            frames[frames.count - 1 - i] *= Float(0.5 - 0.5 * cos(.pi * Double(i) / Double(length)))
        }
    }
}
