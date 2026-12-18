import Accelerate
import DrumCore
import Foundation

/// What an import did. Files are named by their path inside the chosen folder.
public struct ImportReport: Sendable {
    public let kit: Kit
    /// The file each role plays.
    public let matched: [VoiceRole: String]
    /// Sound files that were not needed: no known role, a loop, or a role that another file already plays.
    public let unmatched: [String]
    /// Files that were skipped or shortened and folders that could not be opened, in words for the user.
    public let warnings: [String]
}

public enum KitImportError: LocalizedError, Equatable {
    /// The name of a folder that does not exist or may not be read.
    case folderUnreadable(String)
    case noUsableSounds(folder: String, warnings: [String])

    public var errorDescription: String? {
        switch self {
        case .folderUnreadable(let folder):
            "The folder “\(folder)” could not be opened."
        case .noUsableSounds(let folder, let warnings):
            (["No drum sounds could be used from the folder “\(folder)”. Files need a drum's name in their own name or "
                + "their folder's, such as “Kick 1.wav”, and must be WAV, AIFF, CAF, M4A or MP3."] + warnings)
                .joined(separator: "\n")
        }
    }
}

/// Makes a kit from a folder of one-shots, going by the names of the files.
public enum KitImporter {
    /// Saves a new kit in `kitsDirectory` (created if needed), in a folder named after its ID.
    ///
    /// Looks through subfolders, four levels deep. If several files fit a role, the first usable one in Finder's order
    /// plays it, and files that name the role themselves come before files that are only in a folder that does. Roles
    /// without a file are missing from the kit.
    ///
    /// The folder is only read, never changed. If it comes from a document picker its URL is security-scoped, and the
    /// caller must call `startAccessingSecurityScopedResource()` before this and the matching stop afterwards.
    ///
    /// If this throws, no kit has been saved. An existing kit is never replaced, even if it has the same name. Slow:
    /// call it off the main thread.
    public static func importKit(from folder: URL, name: String, into kitsDirectory: URL,
                                 sampleRate: Double) throws -> ImportReport {
        var (files, warnings) = try soundFiles(in: folder)
        var samples: [VoiceRole: SampleBuffer] = [:]
        var matched: [VoiceRole: String] = [:]
        var skipped: Set<String> = []

        for role in VoiceRole.allCases {
            let candidates = files.filter { $0.role == role && $0.isNamedAfterRole }
                + files.filter { $0.role == role && !$0.isNamedAfterRole }
            for file in candidates {
                do throws(SampleFile.Failure) {
                    let (sample, wasTrimmed) = try SampleFile.read(file.url, sampleRate: sampleRate)
                    if vDSP.maximumMagnitude(sample.frames) >= 0.001 {
                        if wasTrimmed { warnings.append("\(file.path) trimmed to 4 s") }
                        samples[role] = sample
                        matched[role] = file.path
                        break
                    }
                    warnings.append("\(file.path) is silent, so it was skipped")
                } catch {
                    let problem = switch error {
                    case .unreadable: "could not be read"
                    case .empty: "is empty"
                    case .damaged: "is damaged"
                    }
                    warnings.append("\(file.path) \(problem), so it was skipped")
                }
                skipped.insert(file.path)
            }
        }

        guard !samples.isEmpty else {
            throw KitImportError.noUsableSounds(folder: folder.lastPathComponent, warnings: warnings)
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let kit = try save(samples, name: trimmedName.isEmpty ? folder.lastPathComponent : trimmedName,
                           in: kitsDirectory)
        let used = skipped.union(matched.values)
        return ImportReport(kit: kit, matched: matched, unmatched: files.map(\.path).filter { !used.contains($0) },
                            warnings: warnings)
    }
}

// MARK: - Roles

extension KitImporter {
    /// The role a sound file's name stands for; nil if it names none, or is a loop or not a sound file.
    public static func role(forFilename name: String) -> VoiceRole? {
        guard isSoundFile(name) else { return nil }
        let words = words(in: (name as NSString).deletingPathExtension)
        return isLoop(words) ? nil : role(for: words)
    }

    private static func isSoundFile(_ name: String) -> Bool {
        ["wav", "aif", "aiff", "caf", "m4a", "mp3"].contains((name as NSString).pathExtension.lowercased())
    }

    private static func isLoop(_ words: Set<String>) -> Bool {
        !words.isDisjoint(with: ["loop", "break"])
    }

    /// The first rule that fits wins.
    private static func role(for words: Set<String>) -> VoiceRole? {
        func has(_ any: String...) -> Bool { !words.isDisjoint(with: any) }

        if has("hat", "hh", "hihat", "chh", "ohh", "phh", "openhat", "closedhat", "pedalhat") {
            if has("open", "op", "ohh", "openhat") { return .openHat }
            if has("pedal", "pdl", "foot", "phh", "pedalhat") { return .pedalHat }
            return .closedHat
        }
        if has("kick", "bd", "kik", "bassdrum") { return .kick }
        if has("snare", "sd", "snr") { return .snare }
        if has("rim", "stick", "rs", "rimshot") { return .rim }
        if has("clap", "cp") { return .clap }
        if has("tom") {
            if has("low", "lo", "floor", "ft") { return .tomLow }
            return has("hi", "high") ? .tomHigh : .tomMid
        }
        if has("ride") { return .ride }
        if has("crash", "crashes", "cymbal", "cym") { return .crash }
        if has("cowbell", "bell", "cb") { return .cowbell }
        if has("clave") { return .clave }
        if has("shaker", "maraca", "shk") { return .shaker }
        if has("click", "metro", "block") { return .click }
        return nil
    }

    /// The lower-case words of a name, split at anything but letters. Plurals count as the singular too, and
    /// "bass drum" as one word.
    private static func words(in name: String) -> Set<String> {
        let list = name.lowercased().split { !$0.isLetter }.map(String.init)
        var words = Set(list)
        for word in list where word.count > 3 && word.hasSuffix("s") { words.insert(String(word.dropLast())) }
        for (word, next) in zip(list, list.dropFirst()) where word == "bass" && ["drum", "drums"].contains(next) {
            words.insert("bassdrum")
        }
        return words
    }
}

// MARK: - Files

extension KitImporter {
    private struct SoundFile {
        let url: URL
        /// Inside the chosen folder.
        let path: String
        let role: VoiceRole?
        /// False if the role comes from a folder's name.
        let isNamedAfterRole: Bool
    }

    private static let maxFolderDepth = 4

    /// The visible sound files in Finder's order of their names, and warnings about subfolders that cannot be opened.
    private static func soundFiles(in folder: URL) throws -> (files: [SoundFile], warnings: [String]) {
        let manager = FileManager.default
        var unreadable: [String] = []
        guard (try? manager.contentsOfDirectory(atPath: folder.path)) != nil,
              let enumerator = manager.enumerator(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { url, _ in
                    unreadable.append(url.lastPathComponent)
                    return true
                })
        else { throw KitImportError.folderUnreadable(folder.lastPathComponent) }

        var files: [SoundFile] = []
        while let url = enumerator.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values?.isDirectory == true, enumerator.level > maxFolderDepth { enumerator.skipDescendants() }
            guard values?.isRegularFile == true, isSoundFile(url.lastPathComponent) else { continue }
            files.append(soundFile(url, path: url.pathComponents.suffix(enumerator.level), in: folder))
        }
        files.sort {
            let names = ($0.url.lastPathComponent, $1.url.lastPathComponent)
            return names.0 == names.1 ? finderOrder($0.path, $1.path) : finderOrder(names.0, names.1)
        }
        let warnings = unreadable.sorted(by: finderOrder).map {
            "The folder \($0) could not be opened, so it was skipped"
        }
        return (files, warnings)
    }

    /// A file whose own name gives no role takes it from the nearest folder that has one, the chosen folder included.
    /// The chosen folder's name does not make its files loops, though: the user picked it as a kit.
    private static func soundFile(_ url: URL, path: ArraySlice<String>, in folder: URL) -> SoundFile {
        let filename = url.lastPathComponent
        let nameWords = words(in: (filename as NSString).deletingPathExtension)
        let folderWords = path.dropLast().reversed().map(words)
        let ownRole = role(for: nameWords)
        let role = ([nameWords] + folderWords).contains(where: isLoop)
            ? nil : ownRole ?? (folderWords + [words(in: folder.lastPathComponent)]).lazy.compactMap(role).first
        return SoundFile(url: url, path: path.joined(separator: "/"), role: role, isNamedAfterRole: ownRole != nil)
    }
}

// MARK: - Saving

extension KitImporter {
    /// Writes the kit under a hidden name beside its final place, then moves it there in one step.
    static func save(_ samples: [VoiceRole: SampleBuffer], name: String, in kitsDirectory: URL) throws -> Kit {
        let manager = FileManager.default
        try manager.createDirectory(at: kitsDirectory, withIntermediateDirectories: true)
        let temporary = kitsDirectory.appendingPathComponent(".import-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: temporary) }
        try manager.createDirectory(at: temporary, withIntermediateDirectories: false)

        let id = unusedID(for: name, in: kitsDirectory)
        var roles: [String: String] = [:]
        for (role, sample) in samples {
            let file = "\(role.rawValue).caf"
            try SampleFile.write(sample, to: temporary.appendingPathComponent(file))
            roles[role.rawValue] = file
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(KitManifest(id: id, name: name, roles: roles))
            .write(to: temporary.appendingPathComponent(KitManifest.filename))
        // Throws if the folder exists by now.
        try manager.moveItem(at: temporary, to: kitsDirectory.appendingPathComponent(id))
        return Kit(id: id, name: name, samples: samples)
    }

    /// The name in plain lower-case letters, digits and hyphens, with a number if another kit has that ID or folder.
    private static func unusedID(for name: String, in kitsDirectory: URL) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        let plain = latin.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        let parts = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let slug = parts.isEmpty ? "kit" : String(parts.joined(separator: "-").prefix(60))

        let savedIDs = KitLoader.folders(in: kitsDirectory).compactMap { try? KitManifest(folder: $0).id }
        let taken = Set(savedIDs + [SynthKit.id])
        func isTaken(_ id: String) -> Bool {
            taken.contains(id)
                || FileManager.default.fileExists(atPath: kitsDirectory.appendingPathComponent(id).path)
        }
        guard isTaken(slug) else { return slug }
        return (2...).lazy.map { "\(slug)-\($0)" }.first { !isTaken($0) }!
    }
}
