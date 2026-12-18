import DrumCore
import Foundation

/// The `kit.json` in each kit's folder.
struct KitManifest: Codable {
    static let filename = "kit.json"

    let id: String
    let name: String
    /// Role raw values, and the sound file of each in the same folder.
    let roles: [String: String]

    init(id: String, name: String, roles: [String: String]) {
        self.id = id
        self.name = name
        self.roles = roles
    }

    init(folder: URL) throws {
        let data = try Data(contentsOf: folder.appendingPathComponent(Self.filename))
        self = try JSONDecoder().decode(Self.self, from: data)
    }
}

/// Reads the kits that `KitImporter` saved. Slow: call it off the main thread.
public enum KitLoader {
    /// Every kit in the folder, converted to `sampleRate`, sorted by name.
    ///
    /// A sound that cannot be read is left out of its kit. A kit without any sound, or without a readable description,
    /// is left out altogether. No two kits have the same ID, and none has the built-in kit's.
    public static func loadAll(from kitsDirectory: URL, sampleRate: Double) -> [Kit] {
        var ids: Set<String> = [SynthKit.id]
        return folders(in: kitsDirectory)
            .compactMap { kit(in: $0, sampleRate: sampleRate) }
            .filter { ids.insert($0.id).inserted }
            .sorted { $0.name == $1.name ? finderOrder($0.id, $1.id) : finderOrder($0.name, $1.name) }
    }

    /// The visible folders, in a fixed order.
    static func folders(in kitsDirectory: URL) -> [URL] {
        let contents = try? FileManager.default.contentsOfDirectory(
            at: kitsDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
        return (contents ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .sorted { finderOrder($0.lastPathComponent, $1.lastPathComponent) }
    }

    private static func kit(in folder: URL, sampleRate: Double) -> Kit? {
        guard let manifest = try? KitManifest(folder: folder) else { return nil }
        var samples: [VoiceRole: SampleBuffer] = [:]
        for (name, file) in manifest.roles {
            // Only files in the kit's own folder.
            guard let role = VoiceRole(rawValue: name), !file.contains("/") else { continue }
            samples[role] = try? SampleFile.read(folder.appendingPathComponent(file), sampleRate: sampleRate).sample
        }
        return samples.isEmpty ? nil : Kit(id: manifest.id, name: manifest.name, samples: samples)
    }
}

/// Whether `a` comes before `b` in a Finder list: "Kick 2" before "Kick 10", upper and lower case alike. The same in
/// every language, unlike `localizedStandardCompare`.
func finderOrder(_ a: String, _ b: String) -> Bool {
    a.compare(b, options: [.caseInsensitive, .numeric, .widthInsensitive, .forcedOrdering], range: nil,
              locale: Locale(identifier: "en_US")) == .orderedAscending
}
