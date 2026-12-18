import XCTest

final class SmokeTests: XCTestCase {
    @MainActor
    func testMainAreasExist() {
        let app = XCUIApplication(); app.launch()
        for label in ["Boxes", "Library", "Tap pad"] {
            XCTAssertTrue(app.buttons[label].firstMatch.waitForExistence(timeout: 10), label)
        }
        XCTAssertTrue(app.staticTexts["Circle"].exists)
        XCTAssertTrue(app.staticTexts["Rings"].exists)
    }
}
