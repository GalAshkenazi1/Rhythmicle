import Testing
@testable import DrumCore

@Test func meterBarLength() {
    #expect(Meter(4, 4).quarterNotesPerBar == 4)
    #expect(Meter(7, 8).quarterNotesPerBar == 3.5)
    #expect(Meter(12, 8).quarterNotesPerBar == 6)
    #expect(Meter(string: "15/16") == Meter(15, 16))
    #expect(Meter(string: "4/3") == nil)          // unit must be 2, 4, 8 or 16
}

@Test func meterParsesOnlyValidSignatures() {
    #expect(Meter(7, 8).description == "7/8")
    #expect(Meter(string: "32/2") == Meter(32, 2))
    for bad in ["", "4", "4/", "/4", "4/4/4", "0/4", "33/4", "-3/4", "a/b", "4/0"] {
        #expect(Meter(string: bad) == nil, "\(bad)")
    }
}
