import XCTest

final class SmokeTests: XCTestCase {
    @MainActor
    func testFourTabsExist() {
        let app = XCUIApplication(); app.launch()
        for label in ["Circle", "Boxes", "Tap pad", "Library"] {
            XCTAssertTrue(app.tabBars.buttons[label].exists, label)
        }
    }
}
