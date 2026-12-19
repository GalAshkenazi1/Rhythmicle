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

    @MainActor
    func testRockPresetPlaysAndStops() {
        let app = launch(in: .landscapeLeft, screenshot: "before playing")
        let play = app.buttons["Play Rock preset"], stop = app.buttons["Stop"]
        let status = app.staticTexts["Playback status"]
        XCTAssertEqual(status.label, "Stopped")
        play.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "The play button turns into a stop button")

        // Waiting for two different beats proves that the clock runs.
        wait(for: "beat 2", in: status)
        wait(for: "beat 4", in: status)
        wait(for: "Playing", in: status)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "playing"
        attachment.lifetime = .keepAlways
        add(attachment)

        stop.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5), "The stop button turns into a play button")
        XCTAssertEqual(status.label, "Stopped")
    }

    @MainActor
    private func wait(for text: String, in element: XCUIElement) {
        let contains = NSPredicate(format: "label CONTAINS %@", text)
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: contains, object: element)], timeout: 15)
        XCTAssertEqual(result, .completed, "\(text), but it says \(element.label)")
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
