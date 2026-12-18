import DrumCore
import Testing
@testable import DrumAudio

@Test func audioLibraryIsBuiltAgainstTheSameCore() { #expect(DrumAudio.coreVersion == DrumCore.version) }
