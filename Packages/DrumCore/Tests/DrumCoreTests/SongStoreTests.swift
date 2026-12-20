import Foundation
import Testing
@testable import DrumCore

/// A store in its own temporary directory, removed when the test ends.
private final class TempStore {
    let directory: URL
    let store: SongStore

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try SongStore(directory: directory)
    }

    deinit {
        setWritable(true)
        try? FileManager.default.removeItem(at: directory)
    }

    func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    func url(_ id: UUID) -> URL { url("\(id.uuidString).json") }

    func write(_ text: String, to name: String) throws { try Data(text.utf8).write(to: url(name)) }

    func text(_ id: UUID) throws -> String { try String(contentsOf: url(id), encoding: .utf8) }

    func fileNames() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() }

    /// Rewrites a saved song's JSON by hand, the way a bad file would look.
    func edit(_ id: UUID, _ change: (inout [String: Any]) -> Void) throws {
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url(id))) as? [String: Any])
        change(&object)
        try JSONSerialization.data(withJSONObject: object).write(to: url(id))
    }

    func setWritable(_ writable: Bool) {
        try? FileManager.default.setAttributes([.posixPermissions: writable ? 0o755 : 0o555],
                                               ofItemAtPath: directory.path)
    }
}

private func song(_ name: String, at seconds: Double = 1_800_000_000) -> Song {
    var song = Song.blank(name: name)
    song.updatedAt = Date(timeIntervalSince1970: seconds)
    return song
}

private func milliseconds(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }

private func isUnreadable(_ error: any Error) -> Bool {
    if case SongStoreError.unreadable(let reason) = error { !reason.isEmpty } else { false }
}

// MARK: Saving and loading

@Test func saveThenLoadRoundTrips() throws {
    let temp = try TempStore()
    var saved = song("Groove")
    saved.updatedAt = Date()
    saved.boxes[0].rings[0].upsert(Hit(step: 3, velocity: 0.45, offset: -0.21))
    saved.boxes[0].tint = 0x2A1640
    try temp.store.save(saved)

    var loaded = try temp.store.load(id: saved.id)
    #expect(milliseconds(loaded.updatedAt) == milliseconds(saved.updatedAt))
    loaded.updatedAt = saved.updatedAt
    #expect(loaded == saved)
    #expect(try temp.fileNames() == ["\(saved.id.uuidString).json"])
}

@Test func saveReturnsWhatTheListShows() throws {
    let temp = try TempStore()
    var s = song("First")
    func check(_ summary: SongSummary) {
        let listed = temp.store.list().first { $0.id == s.id }
        #expect(summary.id == listed?.id && summary.name == listed?.name && summary.isReadable == listed?.isReadable)
        #expect(summary.fileURL.lastPathComponent == listed?.fileURL.lastPathComponent)
        #expect(milliseconds(summary.updatedAt) == listed.map { milliseconds($0.updatedAt) })
    }
    check(try temp.store.save(s))
    s.name = "Second"
    s.updatedAt += 60.123
    check(try temp.store.save(s))
}

@Test func savingAgainReplacesTheSong() throws {
    let temp = try TempStore()
    var s = song("First")
    try temp.store.save(s)
    s.name = "Second"
    try temp.store.save(s)
    #expect(try temp.store.load(id: s.id) == s)
    #expect(temp.store.list().map(\.name) == ["Second"])
}

@Test func anotherStoreOnTheSameDirectoryFindsTheSongs() throws {
    let temp = try TempStore()
    let s = song("Kept")
    try temp.store.save(s)
    #expect(try SongStore(directory: temp.directory).load(id: s.id) == s)
}

@Test func initThrowsWhenTheDirectoryCannotBeCreated() throws {
    let temp = try TempStore()
    try temp.write("", to: "file")
    #expect(throws: (any Error).self) { try SongStore(directory: temp.url("file")) }
}

@Test func datesAreUTCWithMilliseconds() throws {
    let temp = try TempStore()
    let s = song("T", at: 1_800_000_000.123)
    try temp.store.save(s)
    #expect(try temp.text(s.id).contains("\"2027-01-15T08:00:00.123Z\""))
}

/// Cutting off instead of rounding would move a date back a little on every save.
@Test func datesDoNotDriftWhenSavedRepeatedly() throws {
    let temp = try TempStore()
    for ms in stride(from: 0, to: 1000, by: 7) {
        var s = song("T", at: 1_800_000_000 + Double(ms) / 1000)
        let expected = milliseconds(s.updatedAt)
        for _ in 0..<3 {
            try temp.store.save(s)
            s = try temp.store.load(id: s.id)
        }
        #expect(milliseconds(s.updatedAt) == expected)
    }
}

@Test(arguments: [("2027-01-15T08:00:00Z", 1_800_000_000.0), ("2027-01-15T08:00:00.5Z", 1_800_000_000.5),
                  ("2027-01-15T08:00:00.250Z", 1_800_000_000.25), ("1969-12-31T23:59:59.250Z", -0.75)])
func readsDatesWithAndWithoutAFraction(text: String, seconds: Double) throws {
    let temp = try TempStore()
    let s = song("T")
    try temp.store.save(s)
    try temp.edit(s.id) { $0["updatedAt"] = text }
    #expect(milliseconds(try temp.store.load(id: s.id).updatedAt) == Int(seconds * 1000))
}

// MARK: Listing

@Test func listIsNewestFirst() throws {
    let temp = try TempStore()
    for (name, age) in [("Middle", 2.0), ("Newest", 3.0), ("Oldest", 1.0)] {
        try temp.store.save(song(name, at: 1_800_000_000 + age))
    }
    let list = temp.store.list()
    #expect(list.map(\.name) == ["Newest", "Middle", "Oldest"])
    #expect(list.allSatisfy { $0.isReadable && $0.fileURL == temp.url($0.id) })
}

@Test func listBreaksTiesByName() throws {
    let temp = try TempStore()
    for name in ["C", "A", "D", "B"] { try temp.store.save(song(name)) }
    #expect(temp.store.list().map(\.name) == ["A", "B", "C", "D"])
}

@Test func corruptFileDoesNotHideOthers() throws {
    let temp = try TempStore()
    let good = [song("One"), song("Two")]
    for s in good { try temp.store.save(s) }
    let badID = UUID()
    try temp.write("{", to: "\(badID.uuidString).json")

    let list = temp.store.list()
    #expect(list.count == 3)
    let bad = list.filter { !$0.isReadable }
    #expect(bad.map(\.id) == [badID])
    #expect(bad.map(\.name) == ["\(badID.uuidString).json"])
    #expect(Set(list.filter(\.isReadable).map(\.id)) == Set(good.map(\.id)))
    #expect { try temp.store.load(id: badID) } throws: { isUnreadable($0) }
    #expect(try temp.text(badID) == "{")
}

@Test func unreadableFilesSortByModificationDate() throws {
    let temp = try TempStore()
    try temp.store.save(song("Old", at: 1_000))
    try temp.store.save(song("New", at: 3_000))
    try temp.write("{", to: "bad.json")
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 2_000)],
                                          ofItemAtPath: temp.url("bad.json").path)
    #expect(temp.store.list().map(\.name) == ["New", "bad.json", "Old"])
    #expect(temp.store.list()[1].updatedAt == Date(timeIntervalSince1970: 2_000))
}

@Test func listIgnoresOtherFilesAndFolders() throws {
    let temp = try TempStore()
    try temp.write("{", to: "notes.txt")
    try temp.write("{", to: ".hidden.json")
    try FileManager.default.createDirectory(at: temp.url("folder.json"), withIntermediateDirectories: false)
    #expect(temp.store.list().isEmpty)
}

@Test func fileWithoutAUUIDNameHasAStableIDAndCanBeDeleted() throws {
    let temp = try TempStore()
    try temp.write("{", to: "my beat.json")
    try temp.write("{", to: "other.json")
    let bad = try #require(temp.store.list().first { $0.name == "my beat.json" })
    let again = try #require(SongStore(directory: temp.directory).list().first { $0.name == "my beat.json" })
    #expect(!bad.isReadable && bad.id == again.id)
    // Written out, so that a change of the derivation, or a per-launch seed, is noticed.
    #expect(bad.id.uuidString == "DD1A496F-4311-88F6-84C8-CE1C0DEF4E67")
    #expect(Set(temp.store.list().map(\.id)).count == 2)
    #expect { try temp.store.load(id: bad.id) } throws: { isUnreadable($0) }
    try temp.store.delete(id: bad.id)
    #expect(try temp.fileNames() == ["other.json"])
}

@Test func songUnderAnotherNameIsListedAsUnreadable() throws {
    let temp = try TempStore()
    let s = song("Original")
    try temp.store.save(s)
    let otherID = UUID()
    for name in ["\(otherID.uuidString).json", "copy.json"] {
        try FileManager.default.copyItem(at: temp.url(s.id), to: temp.url(name))
    }
    let list = temp.store.list()
    #expect(list.filter(\.isReadable).map(\.id) == [s.id])
    #expect(Set(list.map(\.id)).count == 3)
    #expect { try temp.store.load(id: otherID) } throws: { isUnreadable($0) }
    for bad in list where !bad.isReadable { try temp.store.delete(id: bad.id) }
    #expect(try temp.store.load(id: s.id) == s)
}

@Test func lowercaseFileNameStillOpens() throws {
    let temp = try TempStore()
    var s = song("Lower")
    try temp.store.save(s)
    let name = "\(s.id.uuidString.lowercased()).json"
    try FileManager.default.moveItem(at: temp.url(s.id), to: temp.url(name))
    #expect(temp.store.list().map(\.id) == [s.id])
    s.name = "Changed"
    try temp.store.save(s)
    #expect(try temp.store.load(id: s.id) == s)
    #expect(try temp.fileNames().count == 1)
}

// MARK: Files that cannot be opened

@Test func futureSchemaIsRejected() throws {
    let temp = try TempStore()
    let id = UUID()
    try temp.write(#"{"schemaVersion": 2, "tracks": "nothing we know"}"#, to: "\(id.uuidString).json")
    #expect(throws: SongStoreError.unsupportedSchema(2)) { try temp.store.load(id: id) }
    #expect(temp.store.list().map(\.isReadable) == [false])
}

@Test(arguments: ["", "{", "[]", "null", "{}", #"{"schemaVersion": 1}"#, #"{"schemaVersion": "1"}"#])
func badContentIsUnreadable(content: String) throws {
    let temp = try TempStore()
    let id = UUID()
    try temp.write(content, to: "\(id.uuidString).json")
    #expect { try temp.store.load(id: id) } throws: { isUnreadable($0) }
    #expect(temp.store.list().map(\.isReadable) == [false])
}

@Test func songThatFailsValidationIsUnreadableButKept() throws {
    let temp = try TempStore()
    let s = song("Too fast")
    try temp.store.save(s)
    try temp.edit(s.id) { $0["bpm"] = 100_000 }
    let before = try temp.text(s.id)
    #expect { try temp.store.load(id: s.id) } throws: { isUnreadable($0) }
    #expect(temp.store.list().map(\.isReadable) == [false])
    #expect(try temp.text(s.id) == before)
}

/// Opening it with the ring repaired would let the next autosave overwrite what the file says.
@Test func songWithABadRingIsUnreadableButKept() throws {
    let temp = try TempStore()
    let s = song("Bad ring")
    try temp.store.save(s)
    try temp.edit(s.id) { object in
        var boxes = object["boxes"] as! [[String: Any]]
        var rings = boxes[0]["rings"] as! [[String: Any]]
        rings[1]["hits"] = [["step": 16, "velocity": 1, "offset": 0]]
        boxes[0]["rings"] = rings
        object["boxes"] = boxes
    }
    let before = try temp.text(s.id)
    #expect { try temp.store.load(id: s.id) } throws: { isUnreadable($0) }
    #expect(temp.store.list().map(\.isReadable) == [false])
    #expect(temp.store.list().map(\.id) == [s.id])
    #expect(try temp.text(s.id) == before)
    #expect(try temp.fileNames() == ["\(s.id.uuidString).json"])
}

@Test func invalidDateIsUnreadable() throws {
    let temp = try TempStore()
    let s = song("T")
    try temp.store.save(s)
    try temp.edit(s.id) { $0["updatedAt"] = "yesterday" }
    #expect { try temp.store.load(id: s.id) } throws: { isUnreadable($0) }
}

// MARK: Failed and risky saves

/// A song that could not be opened again must not replace one that can.
@Test func refusesToSaveASongItCouldNotLoad() throws {
    let temp = try TempStore()
    let good = song("Good")
    try temp.store.save(good)

    var invalid = good
    invalid.bpm = 1_000
    #expect { try temp.store.save(invalid) } throws: { isUnreadable($0) }
    var notANumber = good
    notANumber.bpm = .nan
    #expect(throws: (any Error).self) { try temp.store.save(notANumber) }
    var future = good
    future.schemaVersion = 2
    #expect(throws: SongStoreError.unsupportedSchema(2)) { try temp.store.save(future) }

    #expect(try temp.store.load(id: good.id) == good)
}

@Test func failedFileOperationsThrowAndKeepTheFile() throws {
    let temp = try TempStore()
    let good = song("Good")
    try temp.store.save(good)
    var changed = good
    changed.name = "Changed"

    temp.setWritable(false)
    #expect(throws: (any Error).self) { try temp.store.save(changed) }
    #expect(throws: (any Error).self) { try temp.store.delete(id: good.id) }
    #expect(try temp.store.load(id: good.id) == good)
}

@Test func savingOverAnUnreadableFileKeepsACopyOfIt() throws {
    let temp = try TempStore()
    var s = song("Good")
    let future = #"{"schemaVersion": 2}"#
    for _ in 0..<2 {
        try temp.write(future, to: "\(s.id.uuidString).json")
        try temp.store.save(s)
        s.name += "!"
        try temp.store.save(s)
    }
    #expect(try temp.store.load(id: s.id) == s)
    let kept = temp.store.list().filter { !$0.isReadable }
    #expect(kept.count == 2)
    for file in kept { #expect(try String(contentsOf: file.fileURL, encoding: .utf8) == future) }
}

// MARK: Duplicate and delete

@Test func duplicateGetsNewIDAndName() throws {
    let temp = try TempStore()
    let original = song("Original", at: 1_000)
    try temp.store.save(original)
    let start = Date()
    let copy = try temp.store.duplicate(id: original.id, newName: "Copy")

    #expect(copy.id != original.id && copy.name == "Copy")
    #expect(copy.updatedAt >= start && copy.updatedAt <= Date())
    #expect(copy.boxes == original.boxes && copy.chain == original.chain)
    #expect(try temp.store.load(id: copy.id).name == "Copy")
    #expect(try temp.store.load(id: original.id) == original)
    #expect(temp.store.list().map(\.name) == ["Copy", "Original"])
}

@Test func deleteRemovesFile() throws {
    let temp = try TempStore()
    let gone = song("Gone"), kept = song("Kept")
    try temp.store.save(gone)
    try temp.store.save(kept)
    try temp.store.delete(id: gone.id)
    #expect(temp.store.list().map(\.id) == [kept.id])
    #expect(throws: SongStoreError.notFound(gone.id)) { try temp.store.load(id: gone.id) }
}

@Test func loadMissingThrowsNotFound() throws {
    let temp = try TempStore()
    let id = UUID()
    #expect(throws: SongStoreError.notFound(id)) { try temp.store.load(id: id) }
    #expect(throws: SongStoreError.notFound(id)) { try temp.store.delete(id: id) }
    #expect(throws: SongStoreError.notFound(id)) { try temp.store.duplicate(id: id, newName: "X") }
}
