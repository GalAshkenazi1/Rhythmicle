import DrumCore
import Foundation
import Testing
@testable import DrumCircle

/// Every way an edit could get lost. Each test starts with an empty library.
@MainActor @Suite struct SavingTests {
    private let temp = TempLibrary()
    private let quick = Autosave.Timing(delay: .milliseconds(50), longestWait: .seconds(5), retry: .milliseconds(200))
    private let never = Autosave.Timing(delay: .seconds(60), longestWait: .seconds(60), retry: .seconds(60))

    /// A song on disk, opened.
    private func open(_ name: String = "Mine", timing: Autosave.Timing) throws -> AppModel {
        let song = Song.blank(name: name)
        try temp.store().save(song)
        let model = try temp.launch(song: song, timing: timing)
        return model
    }

    private func listed(_ id: UUID, in model: AppModel) async -> SongSummary? {
        _ = await eventually { model.songs.contains { $0.id == id } }
        return model.songs.first { $0.id == id }
    }

    // MARK: The timer

    @Test func autosaveWritesAfterDebounce() async throws {
        let model = try temp.launch(song: .blank(name: "Mine")), id = model.song.id, start = Date()
        model.setBPM(133)
        try await Task.sleep(for: .milliseconds(600))
        #expect(temp.fileNames.isEmpty, "Not yet")
        model.setBPM(134)
        try await Task.sleep(for: .milliseconds(600))
        #expect(temp.fileNames.isEmpty, "Each edit starts the second again")
        try await Task.sleep(for: .milliseconds(700))
        let saved = try #require(temp.saved(id))
        #expect(saved.bpm == 134 && saved.updatedAt > start)
        #expect(model.songs.map(\.id) == [id], "It is in the list")
        #expect(model.autosave.problem == nil)
    }

    /// Someone who taps a step every half second would otherwise not be saved for as long as he goes on.
    @Test func editingWithoutAPauseIsSavedMeanwhile() async throws {
        let timing = Autosave.Timing(delay: .milliseconds(400), longestWait: .milliseconds(800), retry: .seconds(60))
        let model = try open(timing: timing), id = model.song.id
        for step in 0..<12 {
            model.edit { $0.toggleHit(boxID: $0.boxes[0].id, ring: 0, step: step) }
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect((temp.saved(id)?.boxes[0].rings[0].hits.count ?? 0) > 5)
    }

    @Test func savingDoesNotDisturbPlayback() async throws {
        let model = try open(timing: quick)
        model.play()
        model.setBPM(140)
        temp.engine.calls = []
        #expect(await eventually { temp.saved(model.song.id)?.bpm == 140 })
        #expect(await eventually { !model.autosave.hasUnsavedChanges })
        #expect(temp.engine.calls.isEmpty && model.isPlaying)
    }

    // MARK: Leaving a song

    @Test func openingAnotherSongSavesTheLastEdit() async throws {
        let other = Song.blank(name: "Other")
        try temp.store().save(other)
        let model = try open(timing: never), id = model.song.id
        let mine = try #require(await listed(id, in: model)), others = try #require(await listed(other.id, in: model))
        model.setBPM(133)
        model.open(summary: others)
        #expect(model.song.id == other.id)
        model.open(summary: mine)
        #expect(model.song.id == id && model.song.bpm == 133)
    }

    @Test func openingAPresetSavesTheLastEdit() throws {
        let model = try open(timing: never), id = model.song.id
        model.setBPM(133)
        model.open(preset: model.library.presets[0])
        #expect(model.song.name == "House")
        #expect(temp.saved(id)?.bpm == 133)
    }

    @Test func goingToTheBackgroundSavesAtOnce() throws {
        let model = try open(timing: never)
        model.setBPM(133)
        #expect(model.saveNow())
        #expect(temp.saved(model.song.id)?.bpm == 133)
    }

    /// Tapping the song that is open must not stop it, or take it back to what is on disk.
    @Test func openingTheOpenSongDoesNothing() async throws {
        let model = try open(timing: never), mine = try #require(await listed(model.song.id, in: model))
        model.play()
        model.setBPM(133)
        model.open(summary: mine)
        #expect(model.isPlaying && model.song.bpm == 133)
    }

    // MARK: Songs nobody has touched

    @Test func anUntouchedSongIsNotSaved() async throws {
        var model = try temp.launch(timing: quick)
        #expect(model.song.name == "Rock")
        model.play()
        model.saveNow()
        try await Task.sleep(for: .milliseconds(200))
        #expect(temp.fileNames.isEmpty)
        model = try temp.launch(timing: quick)
        #expect(model.song.name == "Rock" && model.notice == nil)
        model.setBPM(133)
        model.saveNow()
        #expect(temp.fileNames.count == 1)
    }

    @Test func lookingAtASongDoesNotChangeItsFile() async throws {
        let song = Song.blank(name: "Old"), file = temp.songs.appending(path: "\(song.id).json")
        try temp.store().save(song)
        let before = try Data(contentsOf: file), model = try temp.launch(timing: quick)
        model.open(summary: try #require(await listed(song.id, in: model)))
        model.play()
        model.saveNow()
        model.open(preset: model.library.presets[0])
        #expect(try Data(contentsOf: file) == before)
    }

    @Test func openPresetCreatesNewSong() async throws {
        let model = try temp.launch(), preset = model.library.presets[0]
        model.open(preset: preset)
        let first = model.song
        #expect(first.name == preset.name && temp.fileNames == ["\(first.id).json"])
        model.setBPM(200)
        model.open(preset: preset)
        #expect(model.song.id != first.id && temp.fileNames.count == 2)
        #expect(model.song.bpm == 124 && temp.saved(first.id)?.bpm == 200, "The preset is untouched")
        #expect(Set(model.songs.map(\.id)) == [first.id, model.song.id])
    }

    @Test func theLastSongOpensAgain() async throws {
        let first = try temp.launch()
        first.open(preset: first.library.presets[0])
        first.open(preset: first.library.presets[1])
        let id = first.song.id
        first.setBPM(133)
        first.saveNow()
        let second = try temp.launch()
        #expect(second.song.id == id && second.song.bpm == 133)
        // Also one that became a file only through an edit.
        _ = temp.defaults.removeObject(forKey: Library.lastSongKey)
        let third = try temp.launch()
        #expect(third.song.name == "Rock")
        third.setBPM(134)
        third.saveNow()
        #expect(try temp.launch().song.id == third.song.id)
    }

    // MARK: Saving fails

    @Test func aFailedSaveKeepsTheSongOpenAndIsTriedAgain() async throws {
        let model = try open(timing: quick), id = model.song.id
        try temp.breakSongs()
        model.setBPM(133)
        #expect(await eventually { model.autosave.problem != nil })
        #expect(model.autosave.problem?.contains("“Mine”") == true)

        model.open(preset: model.library.presets[0])
        #expect(model.song.id == id && model.song.bpm == 133, "It stays open")
        #expect(model.notice != nil)
        model.saveAs(name: "Copy")
        #expect(model.song.id == id && model.song.name == "Mine")

        model.setBPM(134)
        try temp.repairSongs()
        #expect(await eventually { temp.saved(id)?.bpm == 134 }, "Without another edit")
        #expect(await eventually { model.autosave.problem == nil })
        model.open(preset: model.library.presets[0])
        #expect(model.song.name == "House")
    }

    @Test func aNewSongThatCannotBeSavedStaysOpenToo() async throws {
        let model = try temp.launch(timing: quick)
        try temp.store().save(.blank(name: "Other"))
        try temp.breakSongs()
        model.open(preset: model.library.presets[0])
        #expect(model.song.name == "House" && model.autosave.problem != nil)
        try temp.repairSongs()
        #expect(await eventually { temp.saved(model.song.id) != nil })
    }

    @Test func aMissingFolderIsMadeAgain() throws {
        let model = try open(timing: never)
        model.setBPM(133)
        try FileManager.default.removeItem(at: temp.songs)
        #expect(model.saveNow())
        #expect(temp.saved(model.song.id)?.bpm == 133)
    }

    // MARK: Saves that overtake each other

    @Test func aSlowSaveDoesNotReplaceALaterOne() async throws {
        let model = try open(timing: quick), id = model.song.id
        model.library.files.later { _ in Thread.sleep(forTimeInterval: 0.4) } then: { _ in }
        model.setBPM(133)
        try await Task.sleep(for: .milliseconds(150)) // The save waits behind the sleeper.
        model.setBPM(134)
        #expect(model.saveNow())
        #expect(temp.saved(id)?.bpm == 134)
        try await Task.sleep(for: .milliseconds(100))
        #expect(temp.saved(id)?.bpm == 134 && !model.autosave.hasUnsavedChanges)
    }

    /// An edit made while the save of the one before is on its way is not taken for saved.
    @Test func anEditDuringASaveIsSavedToo() async throws {
        let model = try open(timing: quick), id = model.song.id
        model.library.files.later { _ in Thread.sleep(forTimeInterval: 0.3) } then: { _ in }
        model.setBPM(133)
        try await Task.sleep(for: .milliseconds(280))
        model.setBPM(134)
        #expect(await eventually { temp.saved(id)?.bpm == 134 })
    }

    @Test func anOldFailureDoesNotHideALaterSuccess() async throws {
        let model = try open(timing: quick), id = model.song.id, files = model.library.files, temp = temp
        files.later { _ in
            try temp.breakSongs()
            Thread.sleep(forTimeInterval: 0.3)
        } then: { _ in }
        model.setBPM(133)
        try await Task.sleep(for: .milliseconds(150)) // This save is going to fail …
        files.later(folderIsNeeded: false) { _ in try temp.repairSongs() } then: { _ in }
        model.setBPM(134)
        #expect(model.saveNow()) // … and its failure is heard of after this.
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.autosave.problem == nil && temp.saved(id)?.bpm == 134)
    }

    // MARK: Deleting

    @Test func aDeletedSongIsNotWrittenBack() async throws {
        let other = Song.blank(name: "Other")
        try temp.store().save(other)
        let model = try open(timing: quick), id = model.song.id, mine = try #require(await listed(id, in: model))
        _ = await listed(other.id, in: model)
        model.play()
        model.library.files.later { _ in Thread.sleep(forTimeInterval: 0.3) } then: { _ in }
        model.setBPM(133)
        try await Task.sleep(for: .milliseconds(150)) // One save is on its way,
        model.setBPM(134) // and another waits for the timer.
        model.delete(mine)
        #expect(temp.saved(id) == nil)
        #expect(model.song.id == other.id && !model.isPlaying, "The newest other song is open")
        try await Task.sleep(for: .milliseconds(400))
        #expect(temp.fileNames == ["\(other.id).json"] && model.songs.map(\.id) == [other.id])
        #expect(try temp.launch().song.id == other.id)
    }

    @Test func withoutAnyOtherSongDeletingOpensRock() async throws {
        let model = try open(timing: quick), mine = try #require(await listed(model.song.id, in: model))
        try Data("{".utf8).write(to: temp.songs.appending(path: "broken.json"))
        model.library.refreshSongs()
        #expect(await eventually { model.songs.count == 2 })
        model.delete(mine)
        #expect(model.song.name == "Rock" && temp.fileNames == ["broken.json"])
        #expect(model.notice == nil)
    }

    @Test func deletingAnotherSongLeavesTheOpenOneAlone() async throws {
        let other = Song.blank(name: "Other")
        try temp.store().save(other)
        let model = try open(timing: quick), id = model.song.id, others = try #require(await listed(other.id, in: model))
        model.play()
        model.setBPM(133)
        model.delete(others)
        #expect(model.song.id == id && model.isPlaying && temp.saved(other.id) == nil)
        #expect(await eventually { temp.saved(id)?.bpm == 133 })
    }

    @Test func aSongThatCannotBeDeletedStays() async throws {
        let model = try open(timing: quick), id = model.song.id, mine = try #require(await listed(id, in: model))
        model.setBPM(133)
        try temp.breakSongs()
        model.delete(mine)
        #expect(model.song.id == id && model.notice != nil && model.songs.map(\.id) == [id])
        try temp.repairSongs()
        #expect(await eventually { temp.saved(id)?.bpm == 133 }, "Its last edit is not forgotten")
    }

    // MARK: Names and copies

    @Test func renamingTheOpenSongKeepsItsEdits() async throws {
        let model = try open(timing: never), id = model.song.id, mine = try #require(await listed(id, in: model))
        model.play()
        model.setBPM(133)
        model.rename(mine, to: "  Better ")
        #expect(model.song.name == "Better" && model.isPlaying)
        #expect(temp.saved(id)?.name == "Better" && temp.saved(id)?.bpm == 133)
        #expect(model.songs.map(\.name) == ["Better"])
        model.rename(mine, to: " ")
        #expect(model.song.name == "Better")
    }

    @Test func renamingAnotherSong() async throws {
        let other = Song.blank(name: "Other")
        try temp.store().save(other)
        let model = try open(timing: never), others = try #require(await listed(other.id, in: model))
        model.rename(others, to: "New name")
        #expect(temp.saved(other.id)?.name == "New name" && model.song.name == "Mine")
        #expect(model.songs.first { $0.id == other.id }?.name == "New name")
    }

    @Test func aDuplicateHasTheLatestEdits() async throws {
        let model = try open(timing: never), id = model.song.id, mine = try #require(await listed(id, in: model))
        model.play()
        model.setBPM(133)
        model.duplicate(mine)
        #expect(model.song.id == id && model.isPlaying, "The original stays open")
        #expect(await eventually { model.songs.count == 2 })
        let copy = try #require(model.songs.first { $0.id != id })
        #expect(copy.name == "Mine copy" && temp.saved(copy.id)?.bpm == 133 && temp.saved(id)?.bpm == 133)
        model.duplicate(mine)
        #expect(await eventually { model.songs.contains { $0.name == "Mine copy 2" } })
    }

    @Test func saveAsGoesOnInTheCopy() throws {
        let model = try open(timing: never), id = model.song.id, box = model.selectedBoxID
        model.play()
        model.setBPM(133)
        temp.engine.calls = []
        model.saveAs(name: " ")
        #expect(model.song.id == id)
        model.saveAs(name: " Second ")
        #expect(model.song.id != id && model.song.name == "Second" && model.selectedBoxID == box)
        #expect(temp.engine.calls.isEmpty && model.isPlaying, "Nothing is heard of it")
        model.setBPM(140)
        model.saveNow()
        #expect(temp.saved(id)?.name == "Mine" && temp.saved(id)?.bpm == 133)
        #expect(temp.saved(model.song.id)?.bpm == 140)
        #expect(try temp.launch().song.id == model.song.id)
    }

    // MARK: Files that cannot be read

    @Test func anUnreadableSongIsListedAndCanBeDeleted() async throws {
        let song = Song.blank(name: "Good")
        try temp.store().save(song)
        try Data("{".utf8).write(to: temp.songs.appending(path: "broken.json"))
        let model = try temp.launch()
        #expect(await eventually { model.songs.count == 2 })
        let broken = try #require(model.songs.first { !$0.isReadable }), open = model.song.id
        #expect(broken.name == "broken.json")
        model.open(summary: broken)
        #expect(model.song.id == open && model.notice?.title == "Can't open “broken.json”")
        model.delete(broken)
        #expect(temp.fileNames == ["\(song.id).json"] && model.songs.map(\.id) == [song.id])
    }

    @Test func aLastSongThatCannotBeReadIsLeftAlone() async throws {
        let song = Song.blank(name: "Mine"), file = temp.songs.appending(path: "\(song.id).json")
        try temp.store().save(song)
        temp.defaults.set(song.id.uuidString, forKey: Library.lastSongKey)
        let newer = Data(#"{"schemaVersion": 2}"#.utf8)
        try newer.write(to: file)
        let model = try temp.launch(timing: quick)
        #expect(model.song.name == "Rock" && model.song.id != song.id)
        #expect(model.notice?.text.contains("another version") == true)
        model.setBPM(133)
        model.saveNow()
        #expect(try Data(contentsOf: file) == newer && temp.fileNames.count == 2)
    }

    @Test func aFolderThatCannotBeMadeIsReported() async throws {
        try FileManager.default.createDirectory(at: temp.root, withIntermediateDirectories: true)
        try Data().write(to: temp.songs)
        let model = try temp.launch(timing: quick)
        #expect(await eventually { model.library.folderProblem != nil })
        try FileManager.default.removeItem(at: temp.songs)
        model.setBPM(133)
        #expect(await eventually { temp.saved(model.song.id)?.bpm == 133 })
        #expect(await eventually { model.library.folderProblem == nil })
    }
}
