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
    /// The folder's name.
    case onlyLoops(String)
    /// The kit's name.
    case couldNotSave(String)
    case diskFull(String)

    public var errorDescription: String? {
        switch self {
        case .folderUnreadable(let folder):
            "The folder “\(folder)” could not be opened."
        case .noUsableSounds(let folder, let warnings):
            (["No drum sounds could be used from the folder “\(folder)”. Files need a drum's name in their own name or "
                + "their folder's, such as “Kick 1.wav”, and must be WAV, AIFF, CAF, M4A or MP3."] + warnings)
                .joined(separator: "\n")
        case .onlyLoops(let folder):
            "Going by their names, the files in the folder “\(folder)” are all loops. A kit needs single drum hits."
        case .couldNotSave(let kit):
            "The kit “\(kit)” could not be saved."
        case .diskFull(let kit):
            "The kit “\(kit)” could not be saved, because there is not enough free space."
        }
    }
}

/// Makes a kit from a folder of one-shots, going by the names of the files.
public enum KitImporter {
    /// Saves a new kit in `kitsDirectory` (created if needed), in a folder named after its ID.
    ///
    /// Looks through subfolders, four levels deep. If several files fit a role, the first usable one in Finder's order
    /// plays it. Files that name their drum themselves come before files that are only in a folder that does, and files
    /// from a folder of loops come last. Roles without a file are missing from the kit.
    ///
    /// Silence before a sound is cut, so that it starts on its hit.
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
            let candidates = files.filter { $0.role == role }
            for file in Preference.allCases.flatMap({ level in candidates.filter { $0.preference == level } }) {
                do throws(SampleFile.Failure) {
                    let sound = try SampleFile.readOneShot(file.url, sampleRate: sampleRate)
                    warnings += sound.warnings.map { "\(file.path) \($0)" }
                    samples[role] = sound.sample
                    matched[role] = file.path
                    break
                } catch {
                    warnings.append("\(file.path) \(error.description), so it was skipped")
                    skipped.insert(file.path)
                }
            }
        }

        guard !samples.isEmpty else {
            let loops = files.count(where: \.isLoop)
            if loops > 0, loops == files.count { throw KitImportError.onlyLoops(folder.lastPathComponent) }
            if loops > 0 { warnings.append("\(loops) \(loops == 1 ? "file was" : "files were") left out as loops") }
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
        return isLoop(words) ? nil : match(filename: words, folders: [])?.role
    }

    private static func isSoundFile(_ name: String) -> Bool {
        ["wav", "aif", "aiff", "caf", "m4a", "mp3"].contains((name as NSString).pathExtension.lowercased())
    }

    private static func isLoop(_ words: Set<String>) -> Bool {
        !words.isDisjoint(with: ["loop", "break"])
    }

    /// What one name says: a role, or a drum that comes in several kinds, which other words tell apart.
    private enum Drum: Equatable {
        case role(VoiceRole), hat, tom

        /// The words for each kind, the strongest first.
        var kinds: [(role: VoiceRole, words: Set<String>)] {
            switch self {
            case .role: []
            case .hat: [(.openHat, ["open", "op", "ohh"]), (.pedalHat, ["pedal", "pdl", "foot", "phh"]),
                        (.closedHat, ["closed", "close", "cl", "chh"])]
            case .tom: [(.tomLow, ["low", "lo", "floor", "ft"]), (.tomHigh, ["hi", "high"]),
                        (.tomMid, ["mid"])]
            }
        }
    }

    private static let rules: [(words: Set<String>, drum: Drum)] = [
        (["hat", "hh", "hihat", "chh", "ohh", "phh"], .hat),
        (["kick", "bd", "kik", "bassdrum"], .role(.kick)),
        (["snare", "sd", "snr"], .role(.snare)),
        (["rim", "stick", "rs"], .role(.rim)),
        (["clap", "cp"], .role(.clap)),
        (["tom"], .tom),
        (["ride"], .role(.ride)),
        (["crash", "crashes", "cymbal", "cym"], .role(.crash)),
        (["cowbell", "bell", "cb"], .role(.cowbell)),
        (["clave"], .role(.clave)),
        (["shaker", "maraca", "shk"], .role(.shaker)),
        (["click", "metro", "block"], .role(.click)),
    ]

    /// The drums a name has in it. In a filename the first one counts.
    private static func drums(in words: Set<String>) -> [Drum] {
        rules.filter { !$0.words.isDisjoint(with: words) }.map(\.drum)
    }

    /// The drum a folder is about, if it is only one.
    private static func onlyDrum(inFolder words: Set<String>) -> Drum? {
        let drums = drums(in: words.contains(snareRim) ? words.subtracting(["snare"]) : words)
        return drums.count == 1 ? drums[0] : nil
    }

    /// Stands for "snare" directly before "rim": the rim of the snare drum, not two drums.
    private static let snareRim = "snarerim"

    private static let shortNames: [String: VoiceRole] = [
        "oh": .openHat, "hho": .openHat, "ch": .closedHat, "hhc": .closedHat,
        "lt": .tomLow, "mt": .tomMid, "ht": .tomHigh, "cy": .crash,
    ]

    private static let drumMachines: Set<String> = [
        "tr", "cr", "dr", "lm", "sp", "rz", "mpc", "dmx", "linn", "roland", "oberheim", "simmons",
    ]

    /// The role of a name such as "OH 1" or "TR-808 LT". Beside any other word these letters can mean something else,
    /// as in "Room OH" (an overhead microphone) or "Vox Ch 2" (a channel).
    private static func shortRole(in words: Set<String>) -> VoiceRole? {
        let found = words.intersection(shortNames.keys)
        let others = words.subtracting(found).subtracting(drumMachines).subtracting(["hat", "hh", "hihat", "tom"])
        return found.count == 1 && others.isEmpty ? shortNames[found.first!] : nil
    }

    /// The nearest name that has a drum in it decides, the filename first, then the folders from the inside out. A
    /// folder with several drums ("Kicks & Snares") does not. Only if nothing decides does a short name count,
    /// though not among vocals, where "oh" is sung.
    private static func match(filename: Set<String>, folders: [Set<String>]) -> (role: VoiceRole, by: Preference)? {
        let ownDrum = drums(in: filename).first
        guard let drum = ownDrum ?? folders.lazy.compactMap(onlyDrum).first else {
            let isVocal = folders.contains { !$0.isDisjoint(with: ["vocal", "vocals", "vox"]) }
            return isVocal ? nil : shortRole(in: filename).map { ($0, .shortName) }
        }
        return (role(of: drum, filename: filename, folders: folders), ownDrum == nil ? .folderName : .ownName)
    }

    /// Which hat or tom it is. Any of the names may say it; again the nearest wins.
    private static func role(of drum: Drum, filename: Set<String>, folders: [Set<String>]) -> VoiceRole {
        let fallback: VoiceRole
        switch drum {
        case .role(let role): return role
        case .hat: fallback = .closedHat
        case .tom: fallback = .tomMid
        }
        let kinds = drum.kinds
        func kindsNamed(in words: Set<String>) -> [VoiceRole] {
            let short = shortRole(in: words)
            return kinds.filter { $0.role == short || !$0.words.isDisjoint(with: words) }.map(\.role)
        }
        if let kind = kindsNamed(in: filename).first { return kind }

        // A folder counts if it, or one around it, is about this drum ("Open Hats", "Hats/Open Long"), or if it says
        // nothing else ("Open"), unlike "Open Air Kit". One with several kinds ("Open and Closed Hats") does not tell
        // them apart.
        let folderDrums = folders.map(drums)
        let allKinds = kinds.reduce(into: Set<String>()) { $0.formUnion($1.words) }
        for (i, words) in folders.enumerated() {
            let found = kindsNamed(in: words)
            let isAboutThisDrum = folderDrums[i...].contains { $0.contains(drum) }
            if found.count == 1, isAboutThisDrum || words.isSubset(of: allKinds) { return found[0] }
        }
        return fallback
    }

    /// The lower-case words of a name: split at anything but letters, where lower case turns to upper case, and
    /// between drum words written as one ("sidestick"). Plurals of drum words are made singular. Leaves out words that
    /// only look as if they were about a drum.
    private static func words(in name: String) -> Set<String> {
        var list: [String] = []
        // "Rides, Cymbals" are two things, unlike "Ride Cymbals".
        let name = name.replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "[,+]", with: " plus ", options: .regularExpression)
            .replacingOccurrences(of: #"[(\[]op.?[1z][)\]]"#, with: " ",
                                  options: [.regularExpression, .caseInsensitive])
        for chunk in chunks(of: name) {
            // Names that only sound like loops.
            if ["loopmasters", "loopcloud", "breakbeat", "breakbeats"].contains(chunk.lowercased()) {
                list.append(chunk.lowercased())
                continue
            }
            var spaced = ""
            for character in chunk {
                if character.isUppercase, spaced.last?.isLowercase == true { spaced.append(" ") }
                spaced.append(character)
            }
            list += spaced.lowercased().split(separator: " ").flatMap { drumWords(in: $0) ?? [String($0)] }
        }

        var words: Set<String> = []
        for (i, word) in list.enumerated() {
            let next = i + 1 < list.count ? list[i + 1] : "", before = list[..<i].suffix(2)
            switch word {
            case "lo", "low": if next == "fi" { continue }
            case "hi", "high": if next == "fi" || next == "hat" { continue }
            // The instruments OP-1 and OP-Z, above in brackets. After a hat, though, as in "HAT_OP_1", it is more
            // likely the first open one.
            case "op":
                let followsHat = !Set(list[..<i]).isDisjoint(with: ["hat", "hh", "hihat"])
                if next == "z" || (next == "1" && !followsHat) { continue }
            // Two words for one drum.
            case "cymbal": if ["ride", "hat", "hihat"].contains(before.last) { continue }
            case "bell": if before.last == "ride" { continue }
            case "click": if before.last == "rim" { continue }
            case "rim": if before.last == "snare" { words.insert(snareRim) }
            case "drum": if before.last == "linn" { continue }
            // In "drum and bass drums" it is the style of music.
            case "bass":
                let isStyle = before.first == "drum" && ["and", "n"].contains(before.last)
                if next == "drum", !isStyle { words.insert("bassdrum") }
            default: break
            }
            if word.first?.isNumber != true { words.insert(word) }
        }
        return words
    }

    /// The runs of letters and the runs of digits.
    private static func chunks(of name: String) -> [String] {
        var chunks: [String] = []
        var last: Character = " "
        for character in name {
            defer { last = character }
            guard character.isLetter || character.isNumber else { continue }
            if character.isLetter == last.isLetter, character.isNumber == last.isNumber {
                chunks[chunks.count - 1].append(character)
            } else {
                chunks.append(String(character))
            }
        }
        return chunks
    }

    /// The longest first, so that "hihat" is not taken for "hi" and "hat".
    private static let joinableWords = [
        "maraca", "cymbal", "closed", "shaker", "clave", "crash", "click", "break", "block", "cross", "floor", "pedal",
        "snare", "stick", "hihat", "clap", "drum", "foot", "hand", "high", "kick", "loop", "open", "ride", "shot",
        "side", "bass", "bell", "wood", "cow", "hat", "low", "mid", "rim", "tom", "hh", "hi", "lo",
    ]

    /// The drum words that make up `word` without anything left over; nil if it has other letters too, or is longer
    /// than any sensible name. Trying every way to split it would take very long then.
    private static func drumWords(in word: Substring) -> [String]? {
        guard word.count <= 24 else { return nil }
        if word.isEmpty || word == "s" { return [] }
        for first in joinableWords where word.hasPrefix(first) {
            if let rest = drumWords(in: word.dropFirst(first.count)) { return [first] + rest }
        }
        return nil
    }
}

// MARK: - Files

extension KitImporter {
    /// Which of several files for one role to try first.
    private enum Preference: CaseIterable {
        case ownName, folderName, shortName, loopFolder
    }

    private struct SoundFile {
        let url: URL
        /// Inside the chosen folder.
        let path: String
        let role: VoiceRole?
        let preference: Preference
        let isLoop: Bool
    }

    private static let maxFolderDepth = 4

    /// The visible sound files in Finder's order of their names, and warnings about subfolders that cannot be opened.
    private static func soundFiles(in folder: URL) throws -> (files: [SoundFile], warnings: [String]) {
        let manager = FileManager.default
        let realFolder = folder.resolvingSymlinksInPath()
        var unreadable: [String] = []
        guard (try? manager.contentsOfDirectory(atPath: realFolder.path)) != nil,
              let enumerator = manager.enumerator(
                at: realFolder, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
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

    /// Names that say "loop" rule a file out, with two exceptions. A folder's name does not if the file's own name has
    /// a drum in it ("Break Kit/Kick"), and the chosen folder's never does, because the user picked it as a kit.
    private static func soundFile(_ url: URL, path: ArraySlice<String>, in folder: URL) -> SoundFile {
        let filename = words(in: (url.lastPathComponent as NSString).deletingPathExtension)
        let subfolders = path.dropLast().reversed().map(words)
        let isInLoopFolder = subfolders.contains(where: isLoop)
        let isLoop = isLoop(filename) || (isInLoopFolder && drums(in: filename).isEmpty)
        let folders = subfolders + [words(in: folder.lastPathComponent)]
        let match = isLoop ? nil : match(filename: filename, folders: folders)
        return SoundFile(url: url, path: path.joined(separator: "/"), role: match?.role,
                         preference: isInLoopFolder ? .loopFolder : match?.by ?? .ownName, isLoop: isLoop)
    }
}

// MARK: - Saving

extension KitImporter {
    static func save(_ samples: [VoiceRole: SampleBuffer], name: String, in kitsDirectory: URL) throws -> Kit {
        let directory = kitsDirectory.resolvingSymlinksInPath()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            removeLeftovers(in: directory)
            return try write(samples, name: name, in: directory)
        } catch {
            let free = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
            let needed = samples.values.reduce(0) { $0 + $1.frames.count * MemoryLayout<Float>.size + 16_384 }
            throw saveError(error, name: name, bytesNeeded: needed, bytesFree: free)
        }
    }

    /// What to tell the user when saving fails. Goes by the free space as well, because the errors of `AVAudioFile` do
    /// not say that the disk is full.
    static func saveError(_ error: any Error, name: String, bytesNeeded: Int, bytesFree: Int?) -> KitImportError {
        let errors = [error as NSError] + (error as NSError).underlyingErrors.map { $0 as NSError }
        let saysFull = errors.contains {
            ($0.domain == NSCocoaErrorDomain && $0.code == CocoaError.fileWriteOutOfSpace.rawValue)
                || ($0.domain == NSPOSIXErrorDomain && [ENOSPC, EDQUOT].contains(Int32($0.code)))
        }
        return saysFull || (bytesFree ?? .max) < bytesNeeded ? .diskFull(name) : .couldNotSave(name)
    }

    private static let temporaryPrefix = ".import-"

    /// Writes the kit under a hidden name beside its final place, then moves it there in one step.
    private static func write(_ samples: [VoiceRole: SampleBuffer], name: String, in directory: URL) throws -> Kit {
        let manager = FileManager.default
        let temporary = directory.appendingPathComponent(temporaryPrefix + UUID().uuidString)
        defer { try? manager.removeItem(at: temporary) }
        try manager.createDirectory(at: temporary, withIntermediateDirectories: false)

        var roles: [String: String] = [:]
        for (role, sample) in samples {
            let file = "\(role.rawValue).caf"
            try SampleFile.write(sample, to: temporary.appendingPathComponent(file))
            roles[role.rawValue] = file
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        while true {
            let id = unusedID(for: name, in: directory)
            let destination = directory.appendingPathComponent(id)
            try encoder.encode(KitManifest(id: id, name: name, roles: roles))
                .write(to: temporary.appendingPathComponent(KitManifest.filename))
            do {
                try manager.moveItem(at: temporary, to: destination)
                return Kit(id: id, name: name, samples: samples)
            } catch where exists(destination) {
                // Another import took the ID just now: try the next one.
            }
        }
    }

    /// Unlike `fileExists`, also true for a link that leads nowhere.
    private static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// Removes what an import left behind when the app was stopped in the middle. A day old, so that none is in use.
    private static func removeLeftovers(in directory: URL) {
        let manager = FileManager.default
        let names = (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasPrefix(temporaryPrefix) {
            let url = directory.appendingPathComponent(name)
            guard UUID(uuidString: String(name.dropFirst(temporaryPrefix.count))) != nil,
                  let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey]),
                  values.isDirectory == true, let modified = values.contentModificationDate,
                  modified.timeIntervalSinceNow < -86_400 else { continue }
            try? manager.removeItem(at: url)
        }
    }

    /// The name in plain lower-case letters, digits and hyphens, with a number if another kit has it.
    private static func unusedID(for name: String, in directory: URL) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        let plain = latin.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        // Cut to length, then split again to lose a hyphen at the end.
        let slug = words.joined(separator: "-").prefix(60).split(separator: "-").joined(separator: "-")
        let base = slug.isEmpty ? "kit" : slug

        func isTaken(_ id: String) -> Bool {
            id == SynthKit.id || exists(directory.appendingPathComponent(id))
        }
        guard isTaken(base) else { return base }
        return (2...).lazy.map { "\(base)-\($0)" }.first { !isTaken($0) }!
    }
}
