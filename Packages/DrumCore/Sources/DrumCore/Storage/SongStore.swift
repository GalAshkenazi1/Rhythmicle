import CryptoKit
import Foundation

/// One file in the song library.
public struct SongSummary: Identifiable, Sendable {
    /// The song's ID. An unreadable file has the ID its filename stands for, so that it can still be deleted.
    public let id: UUID
    /// The song's name, or the filename if it is unreadable.
    public let name: String
    /// When the song was last edited, or when the file was last modified if it is unreadable.
    public let updatedAt: Date
    public let isReadable: Bool
    public let fileURL: URL
}

public enum SongStoreError: Error, Equatable {
    case notFound(UUID)
    /// The file's schema version is not the one this app reads (1), whether higher or lower.
    case unsupportedSchema(Int)
    /// Why the file cannot be opened as a song, or why a song was not saved because it could not be opened again.
    case unreadable(String)
}

/// Songs as JSON files in one directory, "<id>.json" each.
///
/// A file that cannot be read is never changed, and is only removed by `delete(id:)`.
public struct SongStore: Sendable {
    private static let schemaVersion = 1

    private let directory: URL

    /// Creates the directory if needed.
    public init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.directory = directory
    }

    /// Every song file, newest first, including those that cannot be opened.
    public func list() -> [SongSummary] {
        ((try? files()) ?? []).map(summary).sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.fileURL.lastPathComponent < $1.fileURL.lastPathComponent
        }
    }

    public func load(id: UUID) throws -> Song {
        try read(existingFile(id: id))
    }

    /// Saves the song as it is, `updatedAt` included. If this throws, the previously saved file is still there.
    ///
    /// A song that could not be loaded again is refused. If the file being replaced is unreadable, a copy of it is
    /// kept beside the song.
    ///
    /// - Returns: The song as `list` now shows it, so that nobody has to read every file again after each save.
    @discardableResult
    public func save(_ song: Song) throws -> SongSummary {
        let data = try Self.encode(song)
        _ = try Self.decode(data)

        guard let existing = try file(id: song.id) else {
            let url = directory.appendingPathComponent("\(song.id.uuidString).json")
            try data.write(to: url, options: .atomic)
            return Self.summary(song, url)
        }
        let backup = try (try? read(existing)) == nil ? copyAside(existing.url) : nil
        do {
            try data.write(to: existing.url, options: .atomic)
        } catch {
            if let backup { try? FileManager.default.removeItem(at: backup) }
            throw error
        }
        return Self.summary(song, existing.url)
    }

    public func delete(id: UUID) throws {
        try FileManager.default.removeItem(at: existingFile(id: id).url)
    }

    /// Saves a copy under a new ID and returns it.
    public func duplicate(id: UUID, newName: String) throws -> Song {
        var copy = try load(id: id)
        copy.id = UUID()
        copy.name = newName
        copy.updatedAt = Date()
        try save(copy)
        return copy
    }
}

// MARK: - Files

extension SongStore {
    private struct File {
        let id: UUID
        let url: URL
    }

    /// The visible .json files, each with an ID of its own that depends only on the filenames.
    private func files() throws -> [File] {
        var ids: Set<UUID> = []
        // In sorted order "ABC….json" comes before "abc….json", so the name the store itself writes gets the ID.
        return try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted().compactMap { name in
            let url = directory.appendingPathComponent(name)
            guard url.pathExtension == "json", !name.hasPrefix("."),
                  (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true else { return nil }
            if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), ids.insert(id).inserted {
                return File(id: id, url: url)
            }
            return File(id: Self.derivedID(filename: name), url: url)
        }
    }

    private func file(id: UUID) throws -> File? {
        try files().first { $0.id == id }
    }

    private func existingFile(id: UUID) throws -> File {
        guard let file = try file(id: id) else { throw SongStoreError.notFound(id) }
        return file
    }

    /// The same filename always gives the same ID (a version 8 UUID, so never one that `UUID()` makes).
    private static func derivedID(filename: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(filename.utf8)).prefix(16))
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    private static func summary(_ song: Song, _ url: URL) -> SongSummary {
        SongSummary(id: song.id, name: song.name, updatedAt: song.updatedAt, isReadable: true, fileURL: url)
    }

    private func summary(_ file: File) -> SongSummary {
        if let song = try? read(file) { return Self.summary(song, file.url) }
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.url.path)
        return SongSummary(id: file.id, name: file.url.lastPathComponent,
                           updatedAt: attributes?[.modificationDate] as? Date ?? .distantPast, isReadable: false,
                           fileURL: file.url)
    }

    private func read(_ file: File) throws -> Song {
        let data: Data
        do {
            data = try Data(contentsOf: file.url)
        } catch {
            throw SongStoreError.unreadable(error.localizedDescription)
        }
        let song = try Self.decode(data)
        guard song.id == file.id else {
            throw SongStoreError.unreadable("The file's name does not match the song inside it.")
        }
        return song
    }

    /// Copies the file to the first free name of the form "<name> (unreadable 1).json".
    private func copyAside(_ url: URL) throws -> URL {
        let stem = url.deletingPathExtension().lastPathComponent
        var number = 1
        while true {
            let copy = directory.appendingPathComponent("\(stem) (unreadable \(number)).json")
            do {
                try FileManager.default.copyItem(at: url, to: copy)
                return copy
            } catch CocoaError.fileWriteFileExists {
                number += 1
            }
        }
    }
}

// MARK: - JSON

extension SongStore {
    private struct Header: Decodable {
        let schemaVersion: Int
    }

    private static let dateStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    private static func encode(_ song: Song) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            // The format style cuts off after the milliseconds. Round first, and land inside the millisecond rather
            // than on its edge, where the nearest Double may be just below it.
            let milliseconds = (date.timeIntervalSince1970 * 1000).rounded()
            var container = encoder.singleValueContainer()
            try container.encode(Date(timeIntervalSince1970: (milliseconds + 0.25) / 1000).formatted(dateStyle))
        }
        return try encoder.encode(song)
    }

    /// Throws only `SongStoreError`. The version is checked first, because a newer file may have any structure.
    private static func decode(_ data: Data) throws -> Song {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = (try? dateStyle.parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text)) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\"\(text)\" is not a date.")
        }

        let song: Song
        do {
            let version = try decoder.decode(Header.self, from: data).schemaVersion
            guard version == schemaVersion else { throw SongStoreError.unsupportedSchema(version) }
            song = try decoder.decode(Song.self, from: data)
        } catch let error as DecodingError {
            throw SongStoreError.unreadable(describe(error))
        }
        let issues = song.validate()
        guard issues.isEmpty else {
            throw SongStoreError.unreadable("The song has values that cannot be played: "
                + issues.map { "\($0)" }.joined(separator: ", "))
        }
        return song
    }

    private static func describe(_ error: DecodingError) -> String {
        let (problem, context): (String, DecodingError.Context) = switch error {
        case .keyNotFound(let key, let context): ("\"\(key.stringValue)\" is missing", context)
        case .valueNotFound(_, let context), .typeMismatch(_, let context), .dataCorrupted(let context):
            (context.debugDescription, context)
        @unknown default: ("\(error)", .init(codingPath: [], debugDescription: ""))
        }
        let path = context.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        return path.isEmpty ? problem : "\(problem) (at \(path))"
    }
}
