import Foundation

/// What the user has set for the whole app.
struct AppSettings: Codable, Equatable {
    static let key = "settings"
    static let latencyOffsets = -50.0...50.0

    /// Added to the latency the system reports, for an output that is later or earlier than it says.
    var latencyOffsetMs = 0.0 { didSet { keepInRange() } }
    var mixWithOthers = false

    init() {}

    /// A setting that is missing or makes no sense gets its default and leaves the others alone, so an older or newer version
    /// of the app never resets them all.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let offset = try? container.decode(Double.self, forKey: .latencyOffsetMs) { latencyOffsetMs = offset }
        if let mix = try? container.decode(Bool.self, forKey: .mixWithOthers) { mixWithOthers = mix }
        keepInRange()
    }

    private mutating func keepInRange() {
        let range = Self.latencyOffsets
        let offset = latencyOffsetMs.isNaN ? 0 : min(max(latencyOffsetMs, range.lowerBound), range.upperBound)
        if offset != latencyOffsetMs { latencyOffsetMs = offset }
    }

    static func load(from defaults: UserDefaults) -> AppSettings {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? AppSettings()
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}
