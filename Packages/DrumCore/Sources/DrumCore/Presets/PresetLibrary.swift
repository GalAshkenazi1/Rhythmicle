import Foundation

/// A built-in beat that new songs can start from.
public struct Preset: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let genre: String
    /// Checked when the library loads. Copied, never handed out, so that no two songs share an ID.
    private let template: Song

    fileprivate init(id: String, name: String, genre: String, template: Song) {
        self.id = id
        self.name = name
        self.genre = genre
        self.template = template
    }

    /// A new song with one box "A", played once per pass of the chain. Every ID in it is fresh on every call.
    public func makeSong() -> Song {
        let boxes = template.boxes.map { box in
            var copy = box
            copy.id = UUID()
            for index in copy.rings.indices { copy.rings[index].id = UUID() }
            return copy
        }
        return Song(name: name, bpm: template.bpm, boxes: boxes,
                    chain: boxes.map { ChainEntry(boxID: $0.id, repeats: 1) })
    }
}

/// Why the preset file was refused. Malformed JSON and unknown voices or styles throw `DecodingError` instead.
public enum PresetError: Error, Hashable, Sendable {
    case missingResource
    case duplicateID(String)
    case badMeter(preset: String, String)
    case badTint(preset: String, String)
    case badStepCount(preset: String, Int)
    /// A step that is outside its ring, listed twice, or not a number.
    case badStep(preset: String, String)
    case badVelocity(preset: String, Double)
    case invalidSong(preset: String, [ValidationIssue])
}

public enum PresetLibrary {
    /// The built-in presets, in the order they are shown.
    public static func load() throws -> [Preset] {
        guard let url = Bundle.module.url(forResource: "Presets", withExtension: "json") else {
            throw PresetError.missingResource
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> [Preset] {
        let presets = try JSONDecoder().decode([PresetDTO].self, from: data).map { try $0.preset() }
        var ids: Set<String> = []
        for preset in presets where !ids.insert(preset.id).inserted {
            throw PresetError.duplicateID(preset.id)
        }
        return presets
    }
}

/// The compact form used in Presets.json. The model types clamp or drop bad values, so everything is checked here
/// first: a mistake in the file has to fail, not quietly change the beat.
private struct PresetDTO: Decodable {
    var id: String
    var name: String
    var genre: String
    var meter: String
    var bpm: Double
    var swing: Double
    /// RRGGBB.
    var tint: String
    /// Outermost first.
    var rings: [RingDTO]

    func preset() throws -> Preset {
        guard let parsedMeter = Meter(string: meter) else { throw PresetError.badMeter(preset: id, meter) }
        guard tint.count == 6, tint.allSatisfy(\.isHexDigit), let colour = UInt32(tint, radix: 16) else {
            throw PresetError.badTint(preset: id, tint)
        }
        let box = Box(name: "A", meter: parsedMeter, rings: try rings.map { try $0.ring(preset: id) },
                      feel: Feel(swing: swing), tint: colour)
        let song = Song(name: name, bpm: bpm, boxes: [box], chain: [ChainEntry(boxID: box.id, repeats: 1)])
        let issues = song.validate()
        guard issues.isEmpty else { throw PresetError.invalidSong(preset: id, issues) }
        return Preset(id: id, name: name, genre: genre, template: song)
    }
}

private struct RingDTO: Decodable {
    var voice: VoiceRole
    var steps: Int
    var hits: [Int]
    /// For every step in `hits`; full velocity when left out.
    var velocity: Double?
    /// Velocity by step: adds hits, or overrides the ones in `hits`.
    var soft: [String: Double]?
    var style: RingStyle?

    func ring(preset: String) throws -> Ring {
        guard Limits.stepCount.contains(steps) else { throw PresetError.badStepCount(preset: preset, steps) }
        var velocities: [Int: Double] = [:]
        for step in hits {
            guard velocities.updateValue(velocity ?? 1, forKey: step) == nil else {
                throw PresetError.badStep(preset: preset, String(step))
            }
        }
        for (key, value) in soft ?? [:] {
            // Only the plain spelling, so that "7" and "07" cannot both claim one step.
            guard let step = Int(key), String(step) == key else {
                throw PresetError.badStep(preset: preset, key)
            }
            velocities[step] = value
        }
        for (step, value) in velocities {
            guard (0..<steps).contains(step) else { throw PresetError.badStep(preset: preset, String(step)) }
            guard Limits.velocity.contains(value) else { throw PresetError.badVelocity(preset: preset, value) }
        }
        return Ring(voice: voice, stepCount: steps, hits: velocities.map { Hit(step: $0.key, velocity: $0.value) },
                    style: style)
    }
}
