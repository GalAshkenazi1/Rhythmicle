import XCTest

final class SmokeTests: XCTestCase {
    override func tearDown() async throws {
        await MainActor.run { XCUIDevice.shared.orientation = .portrait }
    }

    @MainActor
    func testMainAreasShowTogetherInLandscape() {
        let app = launch(in: .landscapeLeft, screenshot: "landscape")
        for label in ["Boxes", "Library", "Tap pad", "Play", "Next step", "Add ring"] {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10) && button.isHittable, label)
        }
        XCTAssertTrue(element("Circle ring 1", in: app).isHittable, "The circle")
    }

    @MainActor
    func testCircleIsNotCoveredInPortrait() {
        let app = launch(in: .portrait, screenshot: "portrait")
        XCTAssertTrue(element("Circle ring 1", in: app).isHittable, "The circle")
        let boxes = app.buttons["Boxes"].firstMatch
        XCTAssertFalse(boxes.exists && boxes.isHittable, "The sidebar starts closed")
        XCTAssertFalse(app.buttons["Add ring"].exists, "The inspector starts closed")
        XCTAssertEqual(element("Circle ring 1", in: app).frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1)

        let toggle = app.buttons["Show Sidebar"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "A button opens the sidebar")
        toggle.tap()
        XCTAssertTrue(boxes.waitForExistence(timeout: 5) && boxes.isHittable, "Boxes")
    }

    /// Whatever the layout was when the app was last open, and after turning the iPad.
    @MainActor
    func testInspectorFollowsTheOrientation() {
        let orientations: [UIDeviceOrientation] = [.portrait, .portrait, .landscapeLeft, .landscapeLeft, .portrait]
        for (index, orientation) in orientations.enumerated() {
            let app = launch(in: orientation, screenshot: "launch \(index + 1)")
            if orientation.isLandscape {
                checkInspectorIsOpen(in: app)
            } else {
                checkInspectorIsClosed(in: app)
                // Left open, so that the next launch finds it like that.
                app.buttons["Show rings"].tap()
                checkInspectorIsOpen(in: app)
            }
            if index == 0 {
                app.buttons["Show rings"].tap()
                checkInspectorIsClosed(in: app)
                XCUIDevice.shared.orientation = .landscapeLeft
                checkInspectorIsOpen(in: app)
                XCUIDevice.shared.orientation = .portrait
                checkInspectorIsClosed(in: app)
                app.buttons["Show rings"].tap()
            }
            // The system remembers the layout when the app leaves the screen.
            if index.isMultiple(of: 2) { XCUIDevice.shared.press(.home) }
            app.terminate()
        }
    }

    @MainActor
    private func checkInspectorIsClosed(in app: XCUIApplication, line: UInt = #line) {
        XCTAssertTrue(app.buttons["Add ring"].waitForNonExistence(timeout: 5), "The inspector", line: line)
        sleep(1)
        XCTAssertEqual(element("Circle ring 1", in: app).frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1,
                       "The circle has the full width", line: line)
    }

    @MainActor
    private func checkInspectorIsOpen(in app: XCUIApplication, line: UInt = #line) {
        XCTAssertTrue(app.buttons["Add ring"].waitForExistence(timeout: 5), "The inspector", line: line)
        sleep(1)
        let next = app.buttons["Next step"], lane = element("Lane 1", in: app)
        XCTAssertTrue(next.isHittable, "The step buttons", line: line)
        XCTAssertLessThan(next.frame.maxX, lane.frame.minX, "The inspector covers the circle", line: line)
    }

    @MainActor
    func testRockPresetPlaysAndStops() {
        let app = launch(in: .landscapeLeft, screenshot: "before playing")
        let play = app.buttons["Play"], stop = app.buttons["Stop"], status = app.staticTexts["Playback status"]
        XCTAssertEqual(status.label, "BPM")
        play.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "The play button turns into a stop button")
        // The count-in and then the beat: the clock runs.
        wait(for: "Count-in", in: status)
        wait(for: "BPM", in: status)
        attachScreenshot("playing")
        stop.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5), "The stop button turns into a play button")
    }

    @MainActor
    func testCircleTogglesHit() {
        let app = launch(in: .portrait, screenshot: "blank", arguments: ["-uitest-blank-song"])
        let kick = element("Circle ring 1", in: app)
        XCTAssertEqual(kick.label, "Kick")
        XCTAssertTrue(value(of: kick).contains("no hits"), value(of: kick))
        // The top of the outermost ring.
        tap(kick, dx: 0.5, dy: 0)
        XCTAssertTrue(value(of: kick).contains("hits on 1"), value(of: kick))
        tap(kick, dx: 0.5, dy: 0)
        XCTAssertTrue(value(of: kick).contains("no hits"), value(of: kick))

        // Beside the circle, at 3 o'clock: the same ring, as it is the selected one.
        tap(kick, dx: 1.06, dy: 0.5)
        XCTAssertTrue(value(of: kick).contains("hits on 5"), value(of: kick))

        app.buttons["Next step"].tap()
        app.buttons["Toggle step"].tap()
        XCTAssertTrue(value(of: kick).contains("hits on 5 and 6"), value(of: kick))
    }

    /// A drag on a hit changes its velocity, and never toggles, in velocity mode or not.
    @MainActor
    func testDragIsNotATap() {
        let app = launch(in: .portrait, screenshot: "blank", arguments: ["-uitest-blank-song"])
        let kick = element("Circle ring 1", in: app)
        tap(kick, dx: 0.5, dy: 0)
        drag(kick, from: CGVector(dx: 0.5, dy: 0), to: CGVector(dx: 0.5, dy: 0.15))
        XCTAssertTrue(value(of: kick).contains("Step 1, hit, 100 percent"), value(of: kick))

        app.buttons["Velocity mode"].tap()
        drag(kick, from: CGVector(dx: 0.5, dy: 0), to: CGVector(dx: 0.5, dy: 0.15))
        XCTAssertTrue(value(of: kick).contains("hits on 1"), value(of: kick))
        XCTAssertFalse(value(of: kick).contains("100 percent"), value(of: kick))
    }

    @MainActor
    func testTempoDragDoesNotOpenTheWheel() {
        let app = launch(in: .portrait, screenshot: "blank", arguments: ["-uitest-blank-song"])
        let tempo = app.buttons["Tempo"]
        drag(tempo, from: CGVector(dx: 0.2, dy: 0.5), to: CGVector(dx: 0.8, dy: 0.5))
        XCTAssertNotEqual(value(of: tempo), "100 BPM")
        XCTAssertFalse(app.buttons["Done"].exists, "The wheel stays closed")
        tempo.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), "A tap opens it")
    }

    @MainActor
    func testRingLanes() {
        let app = launch(in: .landscapeLeft, screenshot: "blank, landscape", arguments: ["-uitest-blank-song"])
        let lane = element("Lane 2", in: app), snare = element("Circle ring 2", in: app)
        XCTAssertTrue(lane.waitForExistence(timeout: 5))
        tap(lane, dx: 0.2, dy: 0.5)
        XCTAssertTrue(value(of: snare).hasPrefix("Step 1"), "A tap selects the ring: \(value(of: snare))")
        lane.buttons["More steps"].tap()
        XCTAssertTrue(value(of: snare).contains("17 steps"), value(of: snare))
        lane.buttons["Mute"].tap()
        XCTAssertTrue(value(of: snare).contains("muted"), value(of: snare))

        app.buttons["Add ring"].tap()
        app.buttons["Cowbell"].tap()
        XCTAssertEqual(element("Circle ring 4", in: app).label, "Cowbell")

        lane.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 1)
        let delete = app.buttons["Delete ring"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "A long press opens the menu")
        attachScreenshot("lane menu")
        delete.tap()
        XCTAssertTrue(element("Circle ring 4", in: app).waitForNonExistence(timeout: 5))
        XCTAssertEqual(snare.label, "Closed hat")
    }

    @MainActor
    func testTappedBoxComesNext() {
        let app = launch(in: .portrait, screenshot: "8 rings", arguments: ["-uitest-full-song"])
        let a = app.buttons["Box A"], b = app.buttons["Box B"]
        XCTAssertEqual(value(of: a), "Current, on screen")
        app.buttons["Play"].tap()
        wait(for: "Count-in", in: app.staticTexts["Playback status"])
        wait(for: "BPM", in: app.staticTexts["Playback status"])
        b.tap()
        attachScreenshot("8 rings, next")
        let becomesCurrent = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH 'Current'"),
                                                       object: b)
        XCTAssertEqual(XCTWaiter.wait(for: [becomesCurrent], timeout: 10), .completed, value(of: b))
        XCTAssertEqual(value(of: a), "")
    }

    // MARK: Helpers

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func value(of element: XCUIElement) -> String { element.value as? String ?? "" }

    @MainActor
    private func tap(_ element: XCUIElement, dx: CGFloat, dy: CGFloat) {
        element.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
    }

    @MainActor
    private func drag(_ element: XCUIElement, from start: CGVector, to end: CGVector) {
        element.coordinate(withNormalizedOffset: start)
            .press(forDuration: 0.05, thenDragTo: element.coordinate(withNormalizedOffset: end))
    }

    @MainActor
    private func wait(for text: String, in element: XCUIElement) {
        let contains = NSPredicate(format: "label CONTAINS %@", text)
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: contains, object: element)], timeout: 15)
        XCTAssertEqual(result, .completed, "\(text), but it says \(element.label)")
    }

    /// Turns the device before launching, so that the app shows the layout it starts with.
    @MainActor
    private func launch(in orientation: UIDeviceOrientation, screenshot name: String,
                        arguments: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10), "Play")
        let window = app.windows.firstMatch.frame
        XCTAssertEqual(window.width > window.height, orientation.isLandscape, "The window did not turn")
        attachScreenshot(name)
        return app
    }

    /// The app's own screenshot comes out cropped in landscape.
    @MainActor
    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
