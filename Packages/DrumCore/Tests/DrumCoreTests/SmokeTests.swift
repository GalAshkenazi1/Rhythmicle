import Testing
@testable import DrumCore

@Test func packageExposesVersion() { #expect(DrumCore.version == "0.1.0") }
