import XCTest

final class SmokeTests: XCTestCase {
    override func tearDown() async throws {
        await MainActor.run { XCUIDevice.shared.orientation = .portrait }
    }

    @MainActor
    func testMainAreasShowTogetherInLandscape() {
        let app = launch(in: .landscapeLeft, screenshot: "landscape")
        for label in ["Boxes", "Library", "Tap pad"] {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10) && button.isHittable, label)
        }
        XCTAssertTrue(app.staticTexts["Circle"].isHittable, "Circle")
        XCTAssertTrue(app.staticTexts["Rings"].isHittable, "Rings")
    }

    @MainActor
    func testCircleIsNotCoveredInPortrait() {
        let app = launch(in: .portrait, screenshot: "portrait")
        XCTAssertTrue(app.staticTexts["Circle"].isHittable, "Circle")
        let boxes = app.buttons["Boxes"].firstMatch
        XCTAssertFalse(boxes.exists && boxes.isHittable, "The sidebar starts closed")

        let toggle = app.buttons["Show Sidebar"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "A button opens the sidebar")
        toggle.tap()
        XCTAssertTrue(boxes.waitForExistence(timeout: 5) && boxes.isHittable, "Boxes")
    }

    /// Turns the device before launching, so that the app shows the layout it starts with.
    @MainActor
    private func launch(in orientation: UIDeviceOrientation, screenshot name: String) -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Circle"].waitForExistence(timeout: 10), "Circle")
        let window = app.windows.firstMatch.frame
        XCTAssertEqual(window.width > window.height, orientation.isLandscape, "The window did not turn")

        // The app's own screenshot comes out cropped in landscape.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        return app
    }
}
