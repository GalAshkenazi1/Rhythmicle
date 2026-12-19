import AVFAudio

/// Everything the app does with `AVAudioSession`.
@MainActor final class AudioSessionManager: AudioOutputMonitoring {
    var onEvent: ((AudioEvent) -> Void)?

    private let session = AVAudioSession.sharedInstance()

    init() {
        observe(AVAudioSession.interruptionNotification, Self.interruption)
        observe(AVAudioSession.routeChangeNotification, Self.routeChange)
        observe(AVAudioSession.mediaServicesWereResetNotification) { _ in .servicesReset }
    }

    var output: AudioOutput {
        AudioOutput(devices: Self.devices(session.currentRoute), sampleRate: session.sampleRate)
    }

    var latency: (output: Double, ioBuffer: Double) { (session.outputLatency, session.ioBufferDuration) }

    func activate(mixWithOthers: Bool) throws {
        try session.setCategory(.playback, options: mixWithOthers ? .mixWithOthers : [])
        // Only a wish: the sound works with any buffer.
        try? session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
    }

    // MARK: Notifications

    /// They come on any thread and are read there, because the route may change again before the main thread gets to them.
    /// Passed on through the main queue, which keeps their order. The manager lives as long as the app, so nobody has to
    /// take the observers away.
    private func observe(_ name: Notification.Name, _ event: @escaping @Sendable (Notification) -> AudioEvent?) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
            guard let event = event(notification) else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.onEvent?(event) }
            }
        }
    }

    nonisolated private static func interruption(_ notification: Notification) -> AudioEvent? {
        func value(_ key: String) -> UInt? { notification.userInfo?[key] as? UInt }
        switch value(AVAudioSessionInterruptionTypeKey).flatMap(AVAudioSession.InterruptionType.init) {
        case .began:
            let reason = value(AVAudioSessionInterruptionReasonKey).flatMap(AVAudioSession.InterruptionReason.init)
            return .interruptionBegan(outputLost: reason == .routeDisconnected)
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: value(AVAudioSessionInterruptionOptionKey) ?? 0)
            return .interruptionEnded(shouldResume: options.contains(.shouldResume))
        default:
            return nil
        }
    }

    nonisolated private static func routeChange(_ notification: Notification) -> AudioEvent? {
        let info = notification.userInfo
        let reason = (info?[AVAudioSessionRouteChangeReasonKey] as? UInt)
            .flatMap(AVAudioSession.RouteChangeReason.init)
        let before = info?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
        let isLost = PlaybackRules.isOutputLost(
            deviceRemoved: reason == .oldDeviceUnavailable, before: before.map(devices) ?? [],
            now: devices(AVAudioSession.sharedInstance().currentRoute))
        return isLost ? .outputLost : .outputMayHaveChanged
    }

    nonisolated private static func devices(_ route: AVAudioSessionRouteDescription) -> [String] {
        route.outputs.map(\.uid)
    }
}
