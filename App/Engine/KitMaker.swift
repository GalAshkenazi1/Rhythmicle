import DrumAudio

/// Makes kits away from the main thread, one at a time. If others are asked for meanwhile, only the latest is made, and
/// only its result is delivered.
@MainActor final class KitMaker {
    private struct Request {
        var source: EngineController.KitSource
        var sampleRate: Double
        var deliver: (ResolvedKit) -> Void
    }

    private var next: Request?
    private var isMaking = false

    func make(_ source: @escaping EngineController.KitSource, sampleRate: Double,
              deliver: @escaping (ResolvedKit) -> Void) {
        next = Request(source: source, sampleRate: sampleRate, deliver: deliver)
        guard !isMaking else { return }
        isMaking = true
        Task {
            while let request = next.take() {
                let source = request.source, sampleRate = request.sampleRate
                let kit = await Task.detached(priority: .userInitiated) { source(sampleRate) }.value
                if next == nil { request.deliver(kit) }
            }
            isMaking = false
        }
    }
}
