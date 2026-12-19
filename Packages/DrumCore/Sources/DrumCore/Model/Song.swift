import Foundation

/// A box and how many times it plays before the chain moves on.
public struct ChainEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var boxID: UUID
    public var repeats: Int

    public init(id: UUID = UUID(), boxID: UUID, repeats: Int) {
        self.id = id
        self.boxID = boxID
        self.repeats = repeats
    }
}

/// Raises the tempo by `stepBPM` every `everyLoops` loops until it reaches `targetBPM`.
public struct TempoTrainer: Codable, Hashable, Sendable {
    public var isOn: Bool
    public var stepBPM: Double
    public var everyLoops: Int
    public var targetBPM: Double

    public init(isOn: Bool = false, stepBPM: Double = 2.0, everyLoops: Int = 4, targetBPM: Double = 120.0) {
        self.isOn = isOn
        self.stepBPM = stepBPM
        self.everyLoops = everyLoops
        self.targetBPM = targetBPM
    }
}

public struct Song: Identifiable, Codable, Hashable, Sendable {
    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var bpm: Double
    public var boxes: [Box]
    public var chain: [ChainEntry]
    public var kitID: String
    public var countInBars: Int
    public var tempoTrainer: TempoTrainer
    public var updatedAt: Date

    public init(schemaVersion: Int = 1, id: UUID = UUID(), name: String, bpm: Double, boxes: [Box],
                chain: [ChainEntry], kitID: String = Song.builtInKitID, countInBars: Int = 1,
                tempoTrainer: TempoTrainer = TempoTrainer(), updatedAt: Date = Date()) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.bpm = bpm
        self.boxes = boxes
        self.chain = chain
        self.kitID = kitID
        self.countInBars = countInBars
        self.tempoTrainer = tempoTrainer
        self.updatedAt = updatedAt
    }

    /// The kit every song starts with. It is built into the app, so it always exists.
    public static let builtInKitID = "synth"

    public func box(_ id: UUID) -> Box? {
        boxes.first { $0.id == id }
    }

    /// A new song: one empty 4/4 box "A" with kick, snare and closed hat rings.
    public static func blank(name: String) -> Song {
        let voices: [VoiceRole] = [.kick, .snare, .closedHat]
        let box = Box(name: "A", meter: Meter(4, 4), rings: voices.map { Ring(voice: $0, stepCount: 16) })
        return Song(name: name, bpm: 100, boxes: [box], chain: [ChainEntry(boxID: box.id, repeats: 1)])
    }
}
