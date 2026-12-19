import DrumCore
import Foundation

/// Which drum a sound is, going by the names of its file and the folders around it.
enum KitNaming {
    /// What decided, the most reliable first. The importer tries the files for a role in this order.
    enum Preference: CaseIterable {
        case ownName, folderName, shortName, loopFolder
    }

    static func role(forFilename name: String) -> VoiceRole? {
        guard isSoundFile(name) else { return nil }
        let words = words(in: (name as NSString).deletingPathExtension)
        return isLoop(words) ? nil : match(filename: words, folders: [])?.role
    }

    static func isSoundFile(_ name: String) -> Bool {
        ["wav", "aif", "aiff", "caf", "m4a", "mp3"].contains((name as NSString).pathExtension.lowercased())
    }

    static func isLoop(_ words: Set<String>) -> Bool {
        !words.isDisjoint(with: ["loop", "break"])
    }

    /// What one name says: a role, or a drum that comes in several kinds, which other words tell apart.
    enum Drum: Equatable {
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
    static func drums(in words: Set<String>) -> [Drum] {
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
    static func match(filename: Set<String>, folders: [Set<String>]) -> (role: VoiceRole, by: Preference)? {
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
    static func words(in name: String) -> Set<String> {
        var list: [String] = [], plurals: Set<Int> = []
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
            for word in spaced.lowercased().split(separator: " ") {
                let parts = drumWords(in: word) ?? [String(word)]
                list += parts
                if parts.joined().count < word.count { plurals.insert(list.count - 1) }
            }
        }

        var words: Set<String> = []
        for (i, word) in list.enumerated() {
            let next = i + 1 < list.count ? list[i + 1] : "", before = list[..<i].suffix(2)
            // "Hats, Cymbals" are two drums, "Hat Cymbals" one.
            let singularBefore = plurals.contains(i - 1) ? nil : before.last
            switch word {
            case "lo", "low": if next == "fi" { continue }
            case "hi", "high": if next == "fi" || next == "hat" { continue }
            // The instruments OP-1 and OP-Z, above in brackets. After a hat, though, as in "HAT_OP_1", it is more
            // likely the first open one.
            case "op":
                let followsHat = !Set(list[..<i]).isDisjoint(with: ["hat", "hh", "hihat"])
                if next == "z" || (next == "1" && !followsHat) { continue }
            // Two words for one drum, if the first is singular.
            case "cymbal": if ["ride", "hat", "hihat"].contains(singularBefore) { continue }
            case "bell": if singularBefore == "ride" { continue }
            case "click": if singularBefore == "rim" { continue }
            case "rim": if singularBefore == "snare" { words.insert(snareRim) }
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
