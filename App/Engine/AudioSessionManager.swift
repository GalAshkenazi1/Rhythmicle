import AVFAudio
import UIKit

/// Everything the app does with `AVAudioSession`.
@MainActor final class AudioSessionManager: AudioOutputMonitoring {
    var onEvent: ((AudioEvent) -> Void)?

    private let session = AVAudioSession.sharedInstance()
    private var wasInBackground = false

    init() {
        observe(AVAudioSession.interruptionNotification, Self.interruption)
        observe(AVAudioSession.routeChangeNotification, Self.routeChange)
        observe(AVAudioSession.mediaServicesWereResetNotification) { _ in .servicesReset }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.wasInBackground = true }
        }
    }

    var output: AudioOutput {
        AudioOutput(devices: Self.devices(session.currentRoute), sampleRate: session.sampleRate)
    }

    var latency: (output: Double, ioBuffer: Double) { (session.outputLatency, session.ioBufferDuration) }

    func activate(mixWithOthers: Bool) throws {
        try session.setCategory(.playback, options: mixWithOthers ? .mixWithOthers : [])
        // Only a wish: the sound works with any buffer.
        try? session.setPreferredIOBufferDuration(0.005)
        // Then the system itself silences the app when headphones disconnect. Without this it does so only for the app
        // that is "Now Playing".
        try? session.setPrefersInterruptionOnRouteDisconnect(true)
        try session.setActive(true)
    }

    func deactivate() {
        // It can only fail while something still plays, and then there is nothing to hand back.
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Notifications

    /// They come on any thread and are read there, because the route may change again before the main thread gets to them.
    /// Passed on through the main queue, which keeps their order. The manager lives as long as the app, so nobody has to
    /// take the observers away.
    private func observe(_ name: Notification.Name, _ event: @escaping @Sendable (Notification) -> AudioEvent?) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
            guard let event = event(notification) else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.send(event) }
            }
        }
    }

    private func send(_ event: AudioEvent) {
        switch event {
        case .interruptionBegan:
            wasInBackground = UIApplication.shared.applicationState == .background
            onEvent?(event)
        case .interruptionEnded(let shouldResume, _):
            onEvent?(.interruptionEnded(shouldResume: shouldResume, stayedInFront: !wasInBackground))
        default:
            onEvent?(event)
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
            // `send` fills in the rest.
            return .interruptionEnded(shouldResume: options.contains(.shouldResume), stayedInFront: false)
        default:
            return nil
        }
    }

    nonisolated private static func routeChange(_ notification: Notification) -> AudioEvent? {
        let info = notification.userInfo
        let reason = (info?[AVAudioSessionRouteChangeReasonKey] as? UInt)
            .flatMap(AVAudioSession.RouteChangeReason.init)
        let before = info?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
        let route = AVAudioSession.sharedInstance().currentRoute
        let isLost = PlaybackRules.isOutputLost(
            deviceRemoved: reason == .oldDeviceUnavailable, before: before.map(devices) ?? [], now: devices(route))
        if isLost { return .outputLost }
        let isBuiltIn = route.outputs.contains { $0.portType == .builtInSpeaker || $0.portType == .builtInReceiver }
        return .routeChanged(explained: explainsDevice(reason, isBuiltIn: isBuiltIn) ? devices(route) : nil)
    }

    /// Whether the reason makes clear that the old device was not lost. When in doubt it does not: then the app only
    /// waits longer.
    nonisolated static func explainsDevice(_ reason: AVAudioSession.RouteChangeReason?, isBuiltIn: Bool) -> Bool {
        switch reason {
        case .override:
            true
        case .newDeviceAvailable, .categoryChange:
            // The second comes with the app's own activation, when the sound may move to headphones. The built-in speaker
            // is also where it goes after a loss, and no new device, so that stays in doubt.
            !isBuiltIn
        default:
            // Among them `routeConfigurationChange`, which by definition is not about another device.
            false
        }
    }

    nonisolated private static func devices(_ route: AVAudioSessionRouteDescription) -> [String] {
        route.outputs.map(\.uid)
    }
}
