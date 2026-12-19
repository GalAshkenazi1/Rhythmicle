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

/// A saved kit without its sounds.
public struct KitInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Reads the kits that `KitImporter` saved.
public enum KitLoader {
    /// Every kit in the folder, sorted by name. Reads only their descriptions, so it is quick; a kit whose sounds have
    /// gone bad is only noticed by `load`.
    ///
    /// A kit without a readable description is left out, and so is one whose ID is not its folder's name, such as a copy
    /// made in Finder. So no two kits have the same ID, and none has the built-in kit's.
    public static func list(in kitsDirectory: URL) -> [KitInfo] {
        folders(in: kitsDirectory)
            .compactMap(manifest)
            .map { KitInfo(id: $0.id, name: $0.name) }
            .sorted { $0.name == $1.name ? finderOrder($0.id, $1.id) : finderOrder($0.name, $1.name) }
    }

    /// One kit, converted to `sampleRate`. Slow: call it off the main thread. A sound that cannot be read is left out. Nil
    /// if there is no kit with that ID, or none of its sounds can be read.
    public static func load(id: String, from kitsDirectory: URL, sampleRate: Double) -> Kit? {
        // Looked up among the folders there are, never made into a path: an ID from a song file can be anything.
        guard let folder = folders(in: kitsDirectory).first(where: { $0.lastPathComponent == id }),
              let manifest = manifest(in: folder) else { return nil }
        var samples: [VoiceRole: SampleBuffer] = [:]
        for (name, file) in manifest.roles {
            let url = folder.appendingPathComponent(file)
            // Only real files in the kit's own folder: no links, no other folders.
            guard let role = VoiceRole(rawValue: name), !file.contains("/"),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            samples[role] = try? SampleFile.read(url, sampleRate: sampleRate)
        }
        return samples.isEmpty ? nil : Kit(id: manifest.id, name: manifest.name, samples: samples)
    }

    /// Every kit that can be read, with its sounds. Takes seconds for a handful of kits: the app wants `list`.
    public static func loadAll(from kitsDirectory: URL, sampleRate: Double) -> [Kit] {
        list(in: kitsDirectory).compactMap { load(id: $0.id, from: kitsDirectory, sampleRate: sampleRate) }
    }

    private static func folders(in kitsDirectory: URL) -> [URL] {
        let contents = try? FileManager.default.contentsOfDirectory(
            at: kitsDirectory.resolvingSymlinksInPath(), includingPropertiesForKeys: [.isDirectoryKey],
            options: .skipsHiddenFiles)
        return (contents ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
    }

    private static func manifest(in folder: URL) -> KitManifest? {
        guard let manifest = try? KitManifest(folder: folder), manifest.id == folder.lastPathComponent,
              manifest.id != SynthKit.id else { return nil }
        return manifest
    }
}

/// Whether `a` comes before `b` in a Finder list: "Kick 2" before "Kick 10", upper and lower case alike. The same in
/// every language, unlike `localizedStandardCompare`.
func finderOrder(_ a: String, _ b: String) -> Bool {
    a.compare(b, options: [.caseInsensitive, .numeric, .widthInsensitive, .forcedOrdering], range: nil,
              locale: Locale(identifier: "en_US")) == .orderedAscending
}
