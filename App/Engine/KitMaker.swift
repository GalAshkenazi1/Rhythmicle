import DrumAudio

/// Makes kits away from the main thread, one at a time, and keeps the latest. If others are asked for meanwhile, only the
/// last one is made after it, and only that is delivered.
@MainActor final class KitMaker {
    /// Makes a kit for exactly this sample rate. Runs in the background, and again when the rate changes.
    typealias Source = @Sendable (_ sampleRate: Double) -> ResolvedKit

    private struct Request {
        var source: Source
        var sampleRate: Double
    }

    /// The latest kit that was finished. While a new source is at work this is still the one before.
    private(set) var kit: ResolvedKit?
    var onReady: ((ResolvedKit) -> Void)?

    private var source: Source
    private var isCurrent = false
    /// The rate at which `source` is at work, or about to be.
    private var requestedRate: Double?
    private var next: Request?
    private var isMaking = false

    init(source: @escaping Source) {
        self.source = source
    }

    func change(to source: @escaping Source, sampleRate: Double) {
        self.source = source
        isCurrent = false
        make(sampleRate: sampleRate)
    }

    /// Sees to it that there is a kit for this rate, or that one is on its way. One for another rate is dropped.
    func prepare(sampleRate: Double) {
        if kit?.sampleRate != sampleRate {
            kit = nil
            isCurrent = false
        }
        if !isCurrent, requestedRate != sampleRate { make(sampleRate: sampleRate) }
    }

    private func make(sampleRate: Double) {
        requestedRate = sampleRate
        next = Request(source: source, sampleRate: sampleRate)
        guard !isMaking else { return }
        isMaking = true
        Task {
            while let request = next.take() {
                let source = request.source, sampleRate = request.sampleRate
                let new = await Task.detached(priority: .userInitiated) { source(sampleRate) }.value
                guard next == nil else { continue }
                assert(new.sampleRate == sampleRate, "A kit source has to keep to the sample rate it is given")
                kit = new
                isCurrent = true
                requestedRate = nil
                onReady?(new)
            }
            isMaking = false
        }
    }
}
