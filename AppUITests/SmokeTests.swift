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
        XCTAssertFalse(app.buttons["Add ring"].exists, "The rings start closed")
        XCTAssertEqual(element("Circle ring 1", in: app).frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1)

        let toggle = app.buttons["Show Sidebar"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "A button opens the sidebar")
        toggle.tap()
        XCTAssertTrue(boxes.waitForExistence(timeout: 5) && boxes.isHittable, "Boxes")
    }

    /// The rings start open in landscape and closed in portrait. What the user chooses instead is kept for each of the
    /// two, also when the app is left or closed.
    @MainActor
    func testRingsStayAsTheUserLeftThem() {
        var app = launch(in: .portrait, screenshot: "rings, first launch")
        checkRingsAreClosed(in: app)
        app.buttons["Show rings"].tap()
        checkRingsAreOpen(in: app)
        attachScreenshot("rings, portrait, open")

        XCUIDevice.shared.orientation = .landscapeLeft
        checkRingsAreOpen(in: app)
        app.buttons["Hide rings"].tap()
        checkRingsAreClosed(in: app)
        attachScreenshot("rings, landscape, closed")
        XCUIDevice.shared.orientation = .portrait
        checkRingsAreOpen(in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        checkRingsAreClosed(in: app)

        XCUIDevice.shared.press(.home)
        app.activate()
        checkRingsAreClosed(in: app)
        XCUIDevice.shared.press(.home)
        app.terminate()
        app = launch(in: .landscapeLeft, screenshot: "rings, landscape, second launch", arguments: ["-uitest-keep"])
        checkRingsAreClosed(in: app)
        app.terminate()
        app = launch(in: .portrait, screenshot: "rings, portrait, third launch", arguments: ["-uitest-keep"])
        checkRingsAreOpen(in: app)
        let toggle = app.buttons["Show Sidebar"].firstMatch
        XCTAssertTrue(toggle.exists && toggle.isHittable, "A button opens the sidebar")
        app.buttons["Hide rings"].tap()
        checkRingsAreClosed(in: app)
    }

    /// Upright there is no room for the sidebar and the rings beside the circle. Then the rings are a sheet, which only
    /// opens when asked for, and they are back beside the circle once the sidebar is closed.
    @MainActor
    func testSidebarAndRingsLeaveRoomForTheCircle() {
        let app = launch(in: .portrait, screenshot: "both, first launch")
        app.buttons["Show rings"].tap()
        checkRingsAreOpen(in: app)

        app.buttons["Show Sidebar"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Add ring"].waitForNonExistence(timeout: 5), "The rings make room, and no sheet opens")
        sleep(1)
        attachScreenshot("both, portrait, sidebar open")
        XCTAssertFalse(app.buttons["Add ring"].exists, "No sheet opens by itself")
        XCTAssertGreaterThanOrEqual(element("Circle ring 1", in: app).frame.width, 290, "The circle")
        XCTAssertGreaterThanOrEqual(app.buttons["Tempo"].frame.width, 60, "The transport")

        app.buttons["Show rings"].tap()
        XCTAssertTrue(app.buttons["Add ring"].waitForExistence(timeout: 5), "The sheet")
        sleep(1)
        attachScreenshot("both, portrait, sheet")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Add ring"].waitForNonExistence(timeout: 5), "The sheet closes")

        app.buttons["Hide Sidebar"].firstMatch.tap()
        checkRingsAreOpen(in: app)

        // A sheet that is open when there is room again does not come back later.
        app.buttons["Show Sidebar"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Add ring"].waitForNonExistence(timeout: 5))
        app.buttons["Show rings"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), "The sheet")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 5), "The sheet makes way for the column")
        checkRingsAreOpen(in: app)
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertFalse(app.buttons["Done"].exists, "No sheet opens by itself")
    }

    @MainActor
    private func checkRingsAreClosed(in app: XCUIApplication, line: UInt = #line) {
        XCTAssertTrue(app.buttons["Add ring"].waitForNonExistence(timeout: 5), "The rings", line: line)
        sleep(1)
        // The transport is as wide as the space there is.
        let right = app.windows.firstMatch.frame.maxX, left = app.buttons["Play"].frame.minX - 24
        XCTAssertEqual(app.buttons["Next step"].frame.maxX, right - 28, accuracy: 4, "Nothing beside the circle", line: line)
        XCTAssertEqual(element("Circle ring 1", in: app).frame.midX, (left + right) / 2, accuracy: 1,
                       "The circle has the full width", line: line)
    }

    @MainActor
    private func checkRingsAreOpen(in app: XCUIApplication, line: UInt = #line) {
        XCTAssertTrue(app.buttons["Add ring"].waitForExistence(timeout: 5), "The rings", line: line)
        sleep(1)
        let next = app.buttons["Next step"], lane = element("Lane 1", in: app)
        XCTAssertTrue(next.isHittable, "The step buttons", line: line)
        XCTAssertLessThan(next.frame.maxX, lane.frame.minX, "The rings cover the circle", line: line)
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

    /// The system takes the finger away in the middle of a drag, so the drag never ends. The next one starts afresh.
    @MainActor
    func testTempoDragAfterOneThatWasBrokenOff() {
        let app = launch(in: .portrait, screenshot: "blank", arguments: ["-uitest-blank-song"])
        let tempo = app.buttons["Tempo"]
        func at(_ x: CGFloat) -> XCUICoordinate {
            tempo.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).withOffset(CGVector(dx: x, dy: 0))
        }
        // Another app comes to the front. The home button is refused during a drag.
        let interruption = Timer(timeInterval: 2.5, repeats: false) { _ in
            MainActor.assumeIsolated { XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate() }
        }
        RunLoop.main.add(interruption, forMode: .common)
        at(0).press(forDuration: 0.05, thenDragTo: at(60), withVelocity: .default, thenHoldForDuration: 5)
        XCTAssertNotEqual(app.state, .runningForeground, "The drag was not broken off")
        app.activate()
        XCTAssertTrue(tempo.waitForExistence(timeout: 5))
        XCTAssertNotEqual(value(of: tempo), "100 BPM", "There was no drag")

        tempo.tap()
        turnWheel(to: "200", in: app)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(value(of: tempo), "200 BPM")
        at(0).press(forDuration: 0.05, thenDragTo: at(30))
        let bpm = Int(value(of: tempo).prefix { $0.isNumber }) ?? 0
        XCTAssertTrue((201...206).contains(bpm), "\(bpm) BPM")
    }

    /// It repeats, and does not open the lane's menu, which a long press anywhere else on the lane does.
    @MainActor
    func testHoldingFewerSteps() {
        let app = launch(in: .landscapeLeft, screenshot: "blank, landscape", arguments: ["-uitest-blank-song"])
        element("Lane 2", in: app).buttons["Fewer steps"].press(forDuration: 2)
        let menuOpens = app.buttons["Delete ring"].waitForExistence(timeout: 2)
        attachScreenshot("held minus")
        XCTAssertFalse(menuOpens, "The menu")
        let snare = value(of: element("Circle ring 2", in: app))
        XCTAssertFalse(snare.contains("16 steps") || snare.contains("15 steps"), snare)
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

    // MARK: Boxes screen

    @MainActor
    func testQueueShowsNext() {
        let app = launch(in: .landscapeLeft, screenshot: "blank, landscape", arguments: ["-uitest-blank-song"])
        let a = element("Card A", in: app), b = element("Card B", in: app), status = app.staticTexts["Playback status"]
        XCTAssertTrue(a.waitForExistence(timeout: 5), "Box A")
        app.buttons["Add box"].tap()
        XCTAssertTrue(b.waitForExistence(timeout: 5), "Box B")
        XCTAssertTrue(value(of: b).contains("on screen"), "A new box is shown: \(value(of: b))")

        // Slow, so that a bar lasts long enough to look at.
        app.buttons["Tempo"].tap()
        turnWheel(to: "40", in: app)
        app.buttons["Done"].tap()
        a.tap()
        app.buttons["Play"].tap()
        wait(for: "Count-in", in: status)
        wait(for: "BPM", in: status)
        XCTAssertTrue(value(of: a).contains("Playing"), value(of: a))
        b.tap()
        wait(forValue: "Next", in: b)
        attachScreenshot("boxes, next")
        b.tap()
        wait(forValue: "on screen", in: b)
        XCTAssertFalse(value(of: b).contains("Next"), "The second tap cancels: \(value(of: b))")
        b.tap()
        wait(forValue: "Playing", in: b)
        XCTAssertFalse(value(of: a).contains("Playing"), value(of: a))
    }

    @MainActor
    func testChain() {
        let app = launch(in: .landscapeLeft, screenshot: "blank, landscape", arguments: ["-uitest-blank-song"])
        let a = element("Card A", in: app), b = element("Card B", in: app)
        let first = app.buttons["Chain 1"], second = app.buttons["Chain 2"]
        app.buttons["Add box"].tap()
        app.buttons["Add to chain"].tap()
        app.buttons["B, 4/4"].tap()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        app.buttons["Chain"].tap()
        wait(forValue: "Plays first", in: first)
        b.tap()
        wait(forValue: "Plays first", in: second)
        XCTAssertEqual(value(of: first), "")

        second.press(forDuration: 1, thenDragTo: first, withVelocity: .slow, thenHoldForDuration: 0.5)
        wait(for: "B, once", in: first)
        first.tap()
        app.buttons["Move later"].tap()
        wait(for: "A, once", in: first)
        attachScreenshot("chain, moved later")
        XCTAssertFalse(app.buttons["Move later"].exists && app.buttons["Move later"].isEnabled, "It is the last")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        first.tap()
        app.buttons["Repeats, more"].tap()
        wait(for: "A, 2 times", in: first)
        attachScreenshot("chain, repeats")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(app.buttons["Repeats, more"].waitForNonExistence(timeout: 5))

        app.buttons["Play"].tap()
        wait(forValue: "Plays first", in: second)
        wait(forValue: "Playing, bar 1 of 1", in: second)
        attachScreenshot("chain, playing")
        wait(forValue: "bar 2 of 2", in: first)
        XCTAssertTrue(value(of: a).contains("bar 2 of 2"), value(of: a))
        b.tap()
        let jam = app.buttons["Jam"]
        XCTAssertTrue(jam.isSelected, "Tapping a box leaves the chain")
        wait(forValue: "Playing", in: b)
        XCTAssertEqual(value(of: second), "")
    }

    @MainActor
    func testBoxMenuAndTrainer() {
        let app = launch(in: .landscapeLeft, screenshot: "blank, landscape", arguments: ["-uitest-blank-song"])
        let a = element("Card A", in: app)
        a.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Delete…"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete…"].isEnabled, "The last box stays")
        attachScreenshot("box menu")
        app.buttons["Duplicate"].tap()
        let b = element("Card B", in: app)
        XCTAssertTrue(b.waitForExistence(timeout: 5))

        b.press(forDuration: 1)
        app.buttons["Tempo…"].tap()
        element("Own tempo", in: app).tap()
        turnWheel(to: "140", in: app)
        attachScreenshot("box tempo")
        app.buttons["Done"].tap()
        wait(forValue: "140 BPM", in: b)

        b.press(forDuration: 1)
        app.buttons["Colour…"].tap()
        app.buttons["Wine"].tap()
        XCTAssertTrue(app.buttons["Wine"].isSelected)
        attachScreenshot("box colour")
        app.buttons["Done"].tap()

        b.press(forDuration: 1)
        app.buttons["Rename…"].tap()
        app.textFields.firstMatch.typeText(" fill")
        attachScreenshot("box rename")
        app.buttons["Rename"].tap()
        let fill = element("Card B fill", in: app)
        XCTAssertTrue(fill.waitForExistence(timeout: 5))

        fill.press(forDuration: 1)
        app.buttons["Delete…"].tap()
        attachScreenshot("box delete")
        app.buttons["Delete"].tap()
        XCTAssertTrue(fill.waitForNonExistence(timeout: 5))

        element("Tempo trainer", in: app).tap()
        let progress = app.staticTexts["Trainer progress"]
        wait(for: "100 now, 120 in 40 loops", in: progress)
        app.buttons["Stop at 120 BPM"].tap()
        turnWheel(to: "101", in: app)
        app.buttons["Done"].tap()
        app.buttons["Stop at, less"].tap()
        wait(for: "already at 100", in: progress)
        XCTAssertFalse(app.buttons["Stop at, less"].isEnabled, "Not below the song's tempo")
        attachScreenshot("trainer, lowest target")
        app.buttons["Stop at, more"].tap()
        attachScreenshot("trainer")
        app.buttons["Off"].tap()
        XCTAssertTrue(app.buttons["Off"].isSelected, "The count-in")
    }

    // MARK: Helpers

    /// The wheel tells its last number only once it has come to rest.
    @MainActor
    private func turnWheel(to value: String, in app: XCUIApplication) {
        app.pickerWheels.firstMatch.adjust(toPickerWheelValue: value)
        sleep(1)
    }

    @MainActor
    private func wait(forValue text: String, in element: XCUIElement) {
        let contains = NSPredicate(format: "value CONTAINS %@", text)
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: contains, object: element)], timeout: 15)
        XCTAssertEqual(result, .completed, "\(text), but it says \(value(of: element))")
    }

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
        // Never the user's songs and settings.
        app.launchArguments = ["-uitest"] + arguments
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
